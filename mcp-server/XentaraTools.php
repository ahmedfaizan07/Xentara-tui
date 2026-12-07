<?php
/**
 * Shared between server.php (stdio transport) and http-server.php (HTTP
 * transport, for running as a persistent service another machine connects
 * to without needing PHP/Composer itself) — everything that doesn't depend
 * on which transport is in use.
 */

declare(strict_types=1);

use Mcp\Exception\ToolCallException;
use Mcp\Schema\ToolAnnotations;
use Mcp\Server\Builder;

/** Strip ANSI escape codes — XentaraWsClient::connect()'s error hints embed color codes for the TUI. */
function stripAnsi(string $s): string
{
    return preg_replace('/\x1b\[[0-9;]*[A-Za-z]/', '', $s);
}

/** @return array{0: string, 1: int, 2: string, 3: ?string} [host, port, user, pass] */
function resolveXentaraCredentials(): array
{
    $cfg = loadConfig();
    $host = getenv('XENTARA_HOST') ?: ($cfg['host'] ?? 'localhost');
    $port = (int)(getenv('XENTARA_PORT') ?: ($cfg['port'] ?? 19670));
    $user = getenv('XENTARA_USER') ?: ($cfg['user'] ?? 'xentara');
    $passEnv = getenv('XENTARA_PASS');
    $pass = ($passEnv !== false && $passEnv !== '') ? $passEnv : ($cfg['pass'] ?? null);
    return [$host, $port, $user, $pass];
}

/**
 * Xentara tools exposed over MCP: browse/lookup/read are always registered,
 * write only when XENTARA_MCP_ALLOW_WRITE=1 (see registerXentaraTools() below).
 */
class XentaraTools
{
    private const UUID_PATTERN = '/^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/';

    /** Connected lazily on the first tool call — see ensureConnected(). */
    private ?XentaraApi $api = null;

    public function __construct(
        private XentaraWsClient $ws,
        private string $host,
        private int $port,
        private string $user,
        private string $pass,
    ) {
    }

    /**
     * Get Xentara server information: version, connected username, and model file path.
     */
    public function serverInfo(): array
    {
        return $this->callWithReconnect(function () {
            $labels = [0 => 'version', 1 => 'user', 2 => 'model_file_path'];
            $out = [];
            foreach ($this->api->serverInfo() as $id => $val) {
                $out[$labels[(int)$id] ?? "info_{$id}"] = $this->cborToPlain($val);
            }
            return $out;
        });
    }

    /**
     * List the children of an element in the Xentara model tree.
     *
     * @param string $path  Dotted primary-key path of the parent element (e.g. "devices.myDevice"),
     *                       or a UUID from a prior browse/read/lookup result. Omit or pass "" for the tree root.
     * @param int    $depth How many levels deep to browse. 1 lists direct children only; higher
     *                       values return further descendants flattened into the same list.
     */
    public function browse(string $path = '', int $depth = 1): array
    {
        return $this->callWithReconnect(function () use ($path, $depth) {
            $uuid = $this->resolveElement($path);
            $entries = normalizeBrowseEntries($this->api->browse($uuid, $depth));
            return array_map(static fn (array $e): array => [
                'primary_key' => $e['key'],
                'uuid' => $e['uuid'],
                'category' => $e['cat'],
                'category_name' => elementCategory($e['cat']),
            ], $entries);
        });
    }

    /**
     * Resolve an element's dotted primary-key path to its UUID.
     *
     * @param string $primaryKey Dotted primary-key path, e.g. "devices.myDevice.sensor1".
     */
    public function lookup(string $primaryKey): array
    {
        return $this->callWithReconnect(function () use ($primaryKey) {
            $uuid = $this->api->lookup($primaryKey);
            if ($uuid === null) {
                throw new \RuntimeException("No element found for primary key '{$primaryKey}'");
            }
            return ['primary_key' => $primaryKey, 'uuid' => $uuid];
        });
    }

    /**
     * Read an element's name, type, category, quality, and current value.
     *
     * @param string $path Dotted primary-key path (e.g. "devices.myDevice.sensor1"), or a UUID
     *                      from a prior browse/read/lookup result.
     */
    public function read(string $path): array
    {
        return $this->callWithReconnect(function () use ($path) {
            $uuid = $this->resolveElement($path);
            $raw = $this->api->read($uuid, [1, 3, 4, 9, 11]);
            $out = ['uuid' => $uuid];
            foreach ($raw as $attrId => $val) {
                $name = attrName((int)$attrId);
                if ((int)$attrId === 9) {
                    $q = ($val instanceof CborTag && $val->tag === 121) ? $val->value : null;
                    $out[$name] = is_int($q) ? ['id' => $q, 'name' => qualityName($q)] : $this->cborToPlain($val);
                    continue;
                }
                $out[$name] = $this->cborToPlain($val);
            }
            return $out;
        });
    }

    /**
     * Write a value to an element's "value" attribute. Disabled unless the operator has
     * explicitly enabled writes (XENTARA_MCP_ALLOW_WRITE=1) — this can change real
     * device/register state on a live Xentara instance.
     *
     * @param string $path  Dotted primary-key path (e.g. "devices.myDevice.sensor1"), or a UUID
     *                       from a prior browse/read/lookup result.
     * @param string $value The value to write, as text — e.g. "true", "42", "23.5", or a plain
     *                       string. Parsed to the matching bool/int/float/string type before sending.
     */
    public function write(string $path, string $value): array
    {
        return $this->callWithReconnect(function () use ($path, $value) {
            $uuid = $this->resolveElement($path);
            $parsed = parseWriteValue($value);
            $this->api->write($uuid, 11, $parsed);
            return ['uuid' => $uuid, 'written' => $parsed];
        });
    }

    /** Empty string → tree root; a UUID-shaped string is used as-is; otherwise resolved via lookup(). */
    private function resolveElement(string $ref): string
    {
        if ($ref === '') return NIL_UUID;
        if (preg_match(self::UUID_PATTERN, $ref)) return $ref;
        $uuid = $this->api->lookup($ref);
        if ($uuid === null) {
            throw new \RuntimeException("No element found for primary key '{$ref}'");
        }
        return $uuid;
    }

    /**
     * Converts a decoded CBOR value into a plain, native, JSON-safe value:
     * unwraps Tag121 (success)/Tag122 (error), Tag37 (UUID) → string, CborBytes → hex string.
     * Ints/floats/bools/strings pass through natively (unlike the TUI's formatValue(), which
     * stringifies everything — a tool result should keep real numeric types).
     */
    private function cborToPlain(mixed $v): mixed
    {
        if ($v instanceof CborTag) {
            if ($v->tag === 121) return $this->cborToPlain($v->value);
            if ($v->tag === 122) {
                $err = $v->value;
                return [
                    'error' => is_array($err) ? ($err[1] ?? 'error') : 'error',
                    'code' => is_array($err) ? ($err[0] ?? null) : null,
                ];
            }
            if ($v->tag === 37 && $v->value instanceof CborBytes) return bytesToUuid($v->value->data);
            return $this->cborToPlain($v->value);
        }
        if ($v instanceof CborBytes) return '0x' . strtoupper(bin2hex($v->data));
        if (is_array($v)) return array_map(fn ($x) => $this->cborToPlain($x), $v);
        return $v;
    }

    /**
     * Connects to Xentara on the first tool call rather than at process startup.
     * Some MCP hosts enforce a startup/handshake timeout shorter than a full
     * TLS+WebSocket handshake to Xentara takes (worse still over an SSH relay) —
     * connecting lazily lets the server answer initialize/tools-list immediately
     * and only pay that latency when a tool is actually invoked.
     */
    private function ensureConnected(): void
    {
        if ($this->api === null) {
            $this->ws->connect($this->host, $this->port, $this->user, $this->pass);
            $this->api = new XentaraApi($this->ws);
            $this->api->clientHello();
        }
    }

    /** Connects on first use, reconnects once on a dropped connection, then always surfaces as a ToolCallException. */
    private function callWithReconnect(callable $fn): mixed
    {
        try {
            $this->ensureConnected();
            return $fn();
        } catch (\Throwable $e) {
            if (isConnectionLostMessage($e->getMessage())) {
                try {
                    $this->ws->disconnect();
                    $this->api = null;
                    $this->ensureConnected();
                    return $fn();
                } catch (\Throwable $e2) {
                    throw new ToolCallException(stripAnsi($e2->getMessage()), previous: $e2);
                }
            }
            throw new ToolCallException(stripAnsi($e->getMessage()), previous: $e);
        }
    }
}

/** Registers the standard Xentara tool set on a builder — shared by both entrypoints. */
function registerXentaraTools(Builder $builder, XentaraTools $tools, bool $allowWrite): Builder
{
    $builder
        ->addTool([$tools, 'serverInfo'], 'xentara_server_info', annotations: new ToolAnnotations(readOnlyHint: true, openWorldHint: false))
        ->addTool([$tools, 'browse'], 'xentara_browse', annotations: new ToolAnnotations(readOnlyHint: true, openWorldHint: false))
        ->addTool([$tools, 'lookup'], 'xentara_lookup', annotations: new ToolAnnotations(readOnlyHint: true, openWorldHint: false))
        ->addTool([$tools, 'read'], 'xentara_read', annotations: new ToolAnnotations(readOnlyHint: true, openWorldHint: false));

    if ($allowWrite) {
        $builder->addTool([$tools, 'write'], 'xentara_write', annotations: new ToolAnnotations(readOnlyHint: false, destructiveHint: true));
    }

    return $builder;
}

/** Shared instructions text for Server::builder()->setInstructions(), identical across both entrypoints. */
function xentaraInstructions(bool $allowWrite): string
{
    return 'Tools for browsing the Xentara model tree and reading element attributes. '
        . 'Pass a dotted primary-key path (e.g. "devices.myDevice.sensor1") or a UUID from a prior result.'
        . ($allowWrite ? ' Writing is enabled — use xentara_write with care, it can change real device state.' : '');
}

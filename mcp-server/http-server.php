<?php
/**
 * Xentara MCP Server — HTTP entrypoint
 * =====================================
 * For when the MCP client (e.g. Claude Desktop) runs on a different machine
 * than this one, and shouldn't need PHP/Composer installed locally: run this
 * once, persistently, on the machine that has network access to Xentara —
 * the client just connects to a URL, no local runtime needed.
 *
 * Run with PHP's built-in server (fine for this — one operator, LAN-only,
 * low request volume):
 *
 *   XENTARA_MCP_ALLOWED_HOSTS=<this-machine's-hostname-or-IP> \
 *   php -S 0.0.0.0:8090 http-server.php
 *
 * Then point the client at http://<this-machine>:8090/ instead of a
 * command/args entry. See mcp-server/README.md for the full setup,
 * including running this as a systemd service so it survives reboots.
 *
 * XENTARA_MCP_ALLOWED_HOSTS is REQUIRED beyond localhost: the SDK's DNS-
 * rebinding protection rejects any request whose Host header isn't on this
 * list, and a request from another machine carries this server's hostname/IP
 * in that header, not "localhost". Comma-separated if you need more than one
 * (e.g. both a hostname and an IP).
 *
 * Same credential/write-gating rules as server.php (the stdio entrypoint) —
 * see its docblock.
 */

declare(strict_types=1);

require __DIR__ . '/vendor/autoload.php';
require __DIR__ . '/../src/XentaraClient.php';
require __DIR__ . '/XentaraTools.php';

use Http\Discovery\Psr17Factory;
use Laminas\HttpHandlerRunner\Emitter\SapiEmitter;
use Mcp\Server;
use Mcp\Server\Session\FileSessionStore;
use Mcp\Server\Transport\Http\Middleware\CorsMiddleware;
use Mcp\Server\Transport\Http\Middleware\DnsRebindingProtectionMiddleware;
use Mcp\Server\Transport\StreamableHttpTransport;

[$host, $port, $user, $pass] = resolveXentaraCredentials();
if ($pass === null || $pass === '') {
    http_response_code(500);
    header('Content-Type: text/plain');
    echo "xentara-mcp: no credentials found. Set XENTARA_HOST/XENTARA_PORT/XENTARA_USER/XENTARA_PASS,\n";
    echo "or save ~/.config/xentara-tui/config.json on this machine (run xentara-tui once).\n";
    exit;
}

// Same lazy-connect design as server.php: don't touch Xentara until a tool is
// actually called, so this responds to initialize/tools-list immediately.
$ws = new XentaraWsClient();
$tools = new XentaraTools($ws, $host, $port, $user, $pass);
$allowWrite = filter_var(getenv('XENTARA_MCP_ALLOW_WRITE') ?: '0', FILTER_VALIDATE_BOOLEAN);

$allowedHosts = array_values(array_filter(array_map(
    'trim',
    explode(',', getenv('XENTARA_MCP_ALLOWED_HOSTS') ?: 'localhost,127.0.0.1,[::1]')
)));

$builder = Server::builder()
    ->setServerInfo('xentara-tui-mcp', '1.0.0')
    ->setInstructions(xentaraInstructions($allowWrite))
    // HTTP has no single long-lived process/pipe like stdio does — PHP's built-in
    // server runs a fresh process per request, so session state (post-handshake
    // capabilities, protocol version) is persisted to disk between requests instead.
    ->setSession(new FileSessionStore(sys_get_temp_dir() . '/xentara-mcp-sessions'));
registerXentaraTools($builder, $tools, $allowWrite);

$request = (new Psr17Factory())->createServerRequestFromGlobals();
$transport = new StreamableHttpTransport(
    $request,
    middleware: [
        new CorsMiddleware(),
        // Defaults to localhost-only; a request relayed from another machine
        // carries this server's own hostname/IP in its Host header instead,
        // which is why XENTARA_MCP_ALLOWED_HOSTS has to include it.
        new DnsRebindingProtectionMiddleware($allowedHosts),
    ],
);

$response = $builder->build()->run($transport);
$ws->disconnect();
(new SapiEmitter())->emit($response);

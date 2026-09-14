#!/usr/bin/env php
<?php
/**
 * Xentara MCP Server — stdio entrypoint
 * ======================================
 * Exposes the Xentara model tree (browse/lookup/read, and optionally write)
 * as MCP tools, so an AI assistant can inspect and operate on it the same
 * way the xentara-tui.php TUI does — over the same WebSocket+CBOR protocol
 * client in ../src/XentaraClient.php.
 *
 * This is the stdio transport: the MCP host launches this as a subprocess
 * on its own machine. If the host machine doesn't have PHP/Composer (e.g.
 * Xentara and this server live on one machine, the MCP client on another),
 * use http-server.php instead — it runs once, persistently, and the client
 * just connects to a URL.
 *
 * Credentials: XENTARA_HOST / XENTARA_PORT / XENTARA_USER / XENTARA_PASS env
 * vars override the saved ~/.config/xentara-tui/config.json (see xentara-tui).
 * Never prompts interactively — stdin is the JSON-RPC channel.
 *
 * Writes are disabled unless XENTARA_MCP_ALLOW_WRITE=1 is set, since this
 * can change real device/register values on a live Xentara instance.
 */

declare(strict_types=1);

require __DIR__ . '/vendor/autoload.php';
require __DIR__ . '/../src/XentaraClient.php';
require __DIR__ . '/XentaraTools.php';

use Mcp\Server;
use Mcp\Server\Transport\StdioTransport;

[$host, $port, $user, $pass] = resolveXentaraCredentials();
if ($pass === null || $pass === '') {
    fwrite(STDERR, "xentara-mcp: no credentials found.\n");
    fwrite(STDERR, "Run 'xentara-tui' once to save a config at ~/.config/xentara-tui/config.json,\n");
    fwrite(STDERR, "or set XENTARA_HOST / XENTARA_PORT / XENTARA_USER / XENTARA_PASS.\n");
    exit(1);
}

// Deliberately does not connect to Xentara here — see XentaraTools::ensureConnected().
// The MCP server starts and answers initialize/tools-list immediately; the first
// actual tool call pays the Xentara connection cost and surfaces any failure as a
// normal tool error instead of a silent process-startup failure.
$ws = new XentaraWsClient();
$tools = new XentaraTools($ws, $host, $port, $user, $pass);
$allowWrite = filter_var(getenv('XENTARA_MCP_ALLOW_WRITE') ?: '0', FILTER_VALIDATE_BOOLEAN);

$builder = Server::builder()
    ->setServerInfo('xentara-tui-mcp', '1.0.0')
    ->setInstructions(xentaraInstructions($allowWrite));
registerXentaraTools($builder, $tools, $allowWrite);

$status = $builder->build()->run(new StdioTransport());
$ws->disconnect();
exit($status);

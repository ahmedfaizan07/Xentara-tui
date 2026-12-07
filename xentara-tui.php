#!/usr/bin/env php
<?php
/**
 * Xentara WebSocket TUI Client
 * ============================
 * A terminal user interface for browsing and reading Xentara built-in skills
 * via the Xentara WebSocket API (CBOR over WSS).
 *
 * Requirements:
 *   - PHP 8.1+
 *   - Extensions: sockets, openssl, mbstring
 *
 * Usage:
 *   xentara-tui                         # uses saved config or prompts on first run
 *   xentara-tui --host h --port p --user u --pass p   # override saved config
 *
 * Config stored at: ~/.config/xentara-tui/config.json
 */

declare(strict_types=1);

require __DIR__ . '/src/XentaraClient.php';

// ─── CLI argument parsing ────────────────────────────────────────────────────
// We parse argv manually instead of using PHP's getopt() because getopt's ::
// (optional-value) mode greedily swallows the next positional argument.
// Supported formats:
//   --key=value        e.g. --host=192.168.1.10
//   --key value        e.g. --host 192.168.1.10
//   --debug            boolean flag (no value)
//   --reset-config     deletes saved credentials and re-prompts

/**
 * Parse CLI arguments into an associative array.
 *
 * @param  array $argv  The raw $argv from the PHP runtime
 * @return array        Parsed key-value pairs (e.g. ['host'=>'localhost', 'debug'=>true])
 */
function parseArgs(array $argv): array
{
    $result = [];
    $keys   = ['host', 'port', 'user', 'pass']; // allowed --key value pairs
    for ($i = 1; $i < count($argv); $i++) {
        $arg = $argv[$i];
        // Handle --key=value format
        if (preg_match('/^--([a-z]+)=(.*)$/', $arg, $m)) {
            $result[$m[1]] = $m[2];
        // Handle --debug boolean flag
        } elseif ($arg === '--debug') {
            $result['debug'] = true;
        // Handle --reset-config flag
        } elseif ($arg === '--reset-config') {
            $result['reset_config'] = true;
        // Handle --key value (two-token) format, only for whitelisted keys
        } elseif (preg_match('/^--([a-z]+)$/', $arg, $m) && in_array($m[1], $keys, true)) {
            $result[$m[1]] = $argv[++$i] ?? '';
        }
    }
    return $result;
}

// ─── Config file persistence ─────────────────────────────────────────────────
// On first run, the user is prompted for host/port/user/pass and the values
// are saved to ~/.config/xentara-tui/config.json (permissions 0600).
// On subsequent runs, saved config is used automatically.
// CLI flags (--host, --port, --user, --pass) override saved values for that session.
// Use --reset-config to delete the saved file and re-prompt.
// configPath()/loadConfig()/saveConfig() now live in src/XentaraClient.php.

function promptInput(string $prompt, string $default = ''): string
{
    $display = $default !== '' ? " [{$default}]" : '';
    echo $prompt . $display . ': ';
    $val = trim(fgets(STDIN));
    return $val !== '' ? $val : $default;
}

function promptPassword(string $prompt): string
{
    echo $prompt . ': ';
    if (PHP_OS_FAMILY !== 'Windows') {
        system('stty -echo');
        $pass = trim(fgets(STDIN));
        system('stty echo');
        echo "\n";
    } else {
        $pass = trim(fgets(STDIN));
    }
    return $pass;
}

$opts  = parseArgs($argv);
$debug = !empty($opts['debug']);
$hasCliFlags = isset($opts['host']) || isset($opts['port']) || isset($opts['user']) || isset($opts['pass']);

// Delete saved config if --reset-config was passed
if (!empty($opts['reset_config'])) {
    $cp = configPath();
    if (file_exists($cp)) unlink($cp);
    echo "Config reset.\n";
}

$saved = loadConfig();

if ($hasCliFlags) {
    // CLI flags override saved config
    $host = $opts['host'] ?? $saved['host'] ?? 'localhost';
    $port = (int)($opts['port'] ?? $saved['port'] ?? 19670);
    $user = $opts['user'] ?? $saved['user'] ?? 'xentara';
    $pass = $opts['pass'] ?? $saved['pass'] ?? null;
} elseif (!empty($saved)) {
    // Use saved config
    $host = $saved['host'] ?? 'localhost';
    $port = (int)($saved['port'] ?? 19670);
    $user = $saved['user'] ?? 'xentara';
    $pass = $saved['pass'] ?? null;
    echo "\033[36mUsing saved config: \033[97m{$user}@{$host}:{$port}\033[0m\n";
} else {
    // First run — interactive setup
    echo "\033[1;36m── Xentara TUI Setup ──\033[0m\n";
    echo "No saved configuration found. Enter connection details:\n\n";
    $host = promptInput('  Host', 'localhost');
    $port = (int)promptInput('  Port', '19670');
    $user = promptInput('  Username', 'xentara');
    $pass = promptPassword('  Password');
    echo "\n";

    // Save for next time
    saveConfig(['host' => $host, 'port' => $port, 'user' => $user, 'pass' => $pass]);
    echo "\033[32mConfig saved to " . configPath() . "\033[0m\n";
}

// If still no password, prompt for it
if ($pass === null || $pass === '') {
    $pass = promptPassword("Password for user '{$user}'");
}

// Cbor/CborBytes/CborTag/CborMap/CborArray, UUID helpers + NIL_UUID,
// XentaraWsClient, and XentaraApi now live in src/XentaraClient.php.
// ─── TUI helpers ─────────────────────────────────────────────────────────────
//
// Terminal rendering utilities using ANSI escape sequences.
// These work in any terminal that supports ECMA-48 / VT100 codes
// (virtually all modern Linux/macOS terminals, Windows Terminal, etc.)
//
// Color constants use SGR (Select Graphic Rendition) codes:
//   ESC[<n>m  where <n> is the SGR parameter number.
//   38;5;N = 256-color foreground,  48;5;N = 256-color background

// ── ANSI escape code constants ──────────────────────────────────────────
const ESC  = "\033";
const RESET = ESC . "[0m";       // reset all attributes
const BOLD  = ESC . "[1m";       // bold/bright
const DIM   = ESC . "[2m";       // dim/faint
const ITALIC= ESC . "[3m";       // italic (not all terminals)
const ULINE = ESC . "[4m";       // underline
const REV   = ESC . "[7m";       // reverse video (swap fg/bg)
const RED   = ESC . "[31m";
const GREEN = ESC . "[32m";
const YELLOW= ESC . "[33m";
const BLUE  = ESC . "[34m";
const MAGENTA = ESC . "[35m";
const CYAN  = ESC . "[36m";
const WHITE = ESC . "[97m";      // bright white
const GRAY  = ESC . "[90m";      // bright black (dark gray)
const BG_DARK  = ESC . "[48;5;235m";  // dark gray background
const BG_SEL   = ESC . "[48;5;24m";   // blue highlight for selected items
const BG_TITLE = ESC . "[48;5;17m";   // dark blue title bar
const BG_STATUS= ESC . "[48;5;236m";  // dark gray status bar
const FG_LIVE  = ESC . "[38;5;48m";   // bright green for live/real-time values
const FG_LABEL = ESC . "[38;5;244m";  // medium gray for field labels
const FG_BOX   = ESC . "[38;5;60m";   // muted blue for box-drawing characters

/** Get terminal dimensions using tput. Fallback: 80x24 */
function termSize(): array
{
    $cols = (int)(shell_exec('tput cols')  ?: 80);
    $rows = (int)(shell_exec('tput lines') ?: 24);
    return [$cols, $rows];
}

function isLocalhost(string $host): bool {
    return in_array(strtolower(trim($host)), ['localhost', '127.0.0.1', '::1'], true);
}

function findXentaraLicenceDir(): ?string {
    $home = getenv('HOME') ?: '/root';
    $dirs = [
        $home . '/.local/share/xentara/licence',
        '/usr/local/share/xentara/licence',
        '/usr/share/xentara/licence',
    ];
    foreach ($dirs as $dir) {
        if (is_dir($dir)) {
            $files = array_filter(scandir($dir), fn($f) => !in_array($f, ['.', '..'], true));
            if (!empty($files)) return $dir;
        }
    }
    return null;
}

function getXentaraNodeId(): ?string {
    $bin = '/usr/bin/xentara-licence-id';
    if (!is_executable($bin)) return null;
    $out = trim((string)shell_exec(escapeshellcmd($bin) . ' 2>/dev/null'));
    return $out !== '' ? $out : null;
}

function clearScreen(): void { echo ESC . "[2J" . ESC . "[H"; }  // clear screen + cursor home
function moveTo(int $row, int $col): void { echo ESC . "[{$row};{$col}H"; } // move cursor to row,col
function hideCursor(): void { echo ESC . "[?25l"; } // hide blinking cursor during drawing
function showCursor(): void { echo ESC . "[?25h"; } // restore cursor visibility on exit

/**
 * Draw a Unicode box-drawing border at the given position.
 * Uses ┌─┐│└┘ characters with optional title in the top border.
 *
 * @param int    $row        Top-left row (1-based)
 * @param int    $col        Top-left column (1-based)
 * @param int    $w          Total width including borders
 * @param int    $h          Total height including borders
 * @param string $title      Optional title text in the top border
 * @param string $titleColor ANSI color for the title (default: FG_BOX+BOLD)
 */
function drawBox(int $row, int $col, int $w, int $h, string $title = '', string $titleColor = ''): void
{
    $inner = $w - 2;
    $tc = $titleColor ?: (FG_BOX . BOLD);
    if ($title) {
        $titleLen = mb_strlen($title);
        $top = FG_BOX . "┌─ " . $tc . $title . FG_BOX . " " . str_repeat("─", max(0, $inner - $titleLen - 3)) . "┐" . RESET;
    } else {
        $top = FG_BOX . "┌" . str_repeat("─", $inner) . "┐" . RESET;
    }
    $bot = FG_BOX . "└" . str_repeat("─", $inner) . "┘" . RESET;
    moveTo($row, $col);      echo $top;
    for ($r = $row+1; $r < $row+$h-1; $r++) {
        moveTo($r, $col);    echo FG_BOX . "│" . RESET . str_repeat(' ', $inner) . FG_BOX . "│" . RESET;
    }
    moveTo($row+$h-1, $col); echo $bot;
}

/**
 * Draw a single line of text within a box, with optional selection highlight.
 * Handles ANSI escape sequences correctly when calculating visible text width
 * (strips escape codes before measuring, so colored text doesn't overflow).
 */
function drawLine(int $row, int $col, int $w, string $text, bool $selected = false): void
{
    $visLen = mb_strlen(preg_replace('/\033\[[0-9;]*m/', '', $text));
    $pad  = str_repeat(' ', max(0, $w - 2 - $visLen));
    moveTo($row, $col + 1);
    if ($selected) {
        echo BG_SEL . WHITE . BOLD . " " . $text . $pad . RESET;
    } else {
        echo " " . $text . str_repeat(' ', max(0, $w - 3 - $visLen)) . RESET;
    }
}

/**
 * Format a CBOR attribute value for display with color coding.
 * Tag 121 (success) = bright green value, Tag 122 (error) = red ✗ message.
 */
function colorValue(mixed $v): string
{
    if ($v instanceof CborTag) {
        if ($v->tag === 121) return FG_LIVE . BOLD . formatValue($v->value) . RESET;
        if ($v->tag === 122) {
            $err = $v->value;
            $msg = is_array($err) ? ($err[1] ?? 'error') : 'error';
            return RED . "✗ " . $msg . RESET;
        }
        return YELLOW . "tag({$v->tag})" . RESET;
    }
    return FG_LIVE . formatValue($v) . RESET;
}

/** Format a raw PHP value as a human-readable string */
function formatValue(mixed $v): string
{
    if ($v === null)              return 'null';
    if ($v === true)              return 'true';
    if ($v === false)             return 'false';
    if ($v instanceof CborBytes)  return '0x' . strtoupper(bin2hex($v->data));
    if ($v instanceof CborTag && $v->tag === 37) return bytesToUuid($v->value->data);
    if ($v instanceof CborTag && $v->tag === 121) return formatValue($v->value);
    if ($v instanceof CborTag && $v->tag === 122) return '(error)';
    if ($v instanceof CborTag) return formatValue($v->value);
    if (is_array($v))             return '{array[' . count($v) . ']}';
    if (is_float($v))             return number_format($v, 6);
    if (is_object($v))            return '{' . get_class($v) . '}';
    return (string)$v;
}

// attrName() now lives in src/XentaraClient.php.

/**
 * Return a colored Unicode icon for each Xentara element category.
 * Categories are integer IDs defined by the Xentara model tree.
 * Each category type gets a distinctive icon and color for quick visual identification.
 */
function categoryIcon(int $cat): string
{
    return match($cat) {
        0  => CYAN  . '◉' . RESET,
        1  => BLUE  . '▸' . RESET,
        2  => GREEN . '◆' . RESET,
        3  => YELLOW. '⏱' . RESET,
        4  => MAGENTA.'⟶' . RESET,
        5  => MAGENTA.'⇉' . RESET,
        6  => YELLOW. '⚙' . RESET,
        7  => YELLOW. '⚙' . RESET,
        8  => BLUE  . '◫' . RESET,
        9  => GREEN . '◫' . RESET,
        10 => CYAN  . '⇄' . RESET,
        11 => MAGENTA.'μ' . RESET,
        12 => RED   . '⬡' . RESET,
        13 => CYAN  . '⛁' . RESET,
        14 => YELLOW. '⇌' . RESET,
        15 => GRAY  . '★' . RESET,
        default => GRAY . '·' . RESET,
    };
}

/** Return the ANSI color code associated with an element category */
function categoryColor(int $cat): string
{
    return match($cat) {
        0  => CYAN,
        1  => BLUE,
        2  => GREEN,
        3  => YELLOW,
        4, 5 => MAGENTA,
        6, 7 => YELLOW,
        8  => BLUE,
        9  => GREEN,
        10 => CYAN,
        11 => MAGENTA,
        12 => RED,
        13 => CYAN,
        14 => YELLOW,
        15 => GRAY,
        default => WHITE,
    };
}

/**
 * Render a quality value as a colored badge string.
 * Quality is a Xentara attribute (ID 9); see qualityName() in src/XentaraClient.php
 * for the plain-text 0-3 mapping this wraps with color.
 */
function qualityBadge(int $q): string
{
    return match($q) {
        0 => GREEN . '● ' . qualityName($q) . RESET,
        1 => YELLOW . '● ' . qualityName($q) . RESET,
        2 => YELLOW . BOLD . '● ' . qualityName($q) . RESET,
        3 => RED . '● ' . qualityName($q) . RESET,
        default => GRAY . '● ' . qualityName($q) . RESET,
    };
}

// elementCategory() now lives in src/XentaraClient.php.

// ─── Main TUI App ─────────────────────────────────────────────────────────────
//
// The App class is the main TUI (Terminal User Interface) controller.
// It implements a two-pane layout:
//
//   Left pane:  Model tree browser with scrollable list of elements
//   Right pane: Detail view showing attributes of the selected element
//
// Architecture:
//   - Navigation is stack-based: entering a child pushes onto navStack,
//     backspace pops. Each stack entry stores the browsed children.
//   - The main loop uses stream_select() to multiplex between keyboard
//     input (STDIN) and WebSocket data (server events/pings).
//   - When an element is selected, static attributes are read once (opcode 4)
//     and live attributes (value, quality) are subscribed (opcode 6).
//   - Subscription events trigger partial redraws (drawDetailValues) to
//     avoid full-screen flicker on every value change.
//   - Full redraws use cursor-home (ESC[H) instead of clear-screen (ESC[2J)
//     to eliminate visible flashing.

class App
{
    private XentaraApi $api;
    private XentaraWsClient $ws;

    /**
     * Navigation stack: each entry is ['uuid'=>string, 'name'=>string, 'items'=>array]
     * Items are arrays of ['key'=>primaryKey, 'uuid'=>uuid, 'cat'=>categoryInt]
     */
    private array $navStack = [];
    /** Currently highlighted item index within the current level */
    private int   $cursor   = 0;
    /** Scroll offset (first visible item index) for the left pane list */
    private int   $scroll   = 0;

    /** @var array Attribute values for the currently selected element (attrId => value) */
    private array  $detail    = [];
    /** UUID of the element whose details are currently displayed */
    private string $detailUuid = '';
    /** Active subscription UUID for live updates (empty string = no subscription) */
    private string $subscriptionId = '';

    /** Status bar message shown at the bottom of the screen */
    private string $status = 'Connected. Use ↑↓ to navigate, Enter to drill down, Backspace to go up, r to read, q to quit.';

    /** Current terminal dimensions (updated on each draw cycle) */
    private int $cols = 80;
    private int $rows = 24;

    /** Whether the WebSocket connection is currently lost */
    private bool $disconnected = false;

    /** Stored connection credentials for reconnect */
    private string $connHost;
    private int    $connPort;
    private string $connUser;
    private string $connPass;

    public function __construct(XentaraApi $api, XentaraWsClient $ws, string $host, int $port, string $user, string $pass)
    {
        $this->api = $api;
        $this->ws  = $ws;
        $this->connHost = $host;
        $this->connPort = $port;
        $this->connUser = $user;
        $this->connPass = $pass;
    }

    /**
     * Main application loop.
     *
     * 1. Sends Client Hello to negotiate protocol version
     * 2. Browses the root of the model tree
     * 3. Enters the event loop: reads keyboard input, processes WebSocket
     *    events, and redraws the screen as needed
     * 4. On exit (q key), cancels subscriptions and restores terminal state
     */
    public function run(): void
    {
        [$this->cols, $this->rows] = termSize();

        // 1. Client Hello
        $this->setStatus('Sending Client Hello...');
        try {
            $this->api->clientHello();
        } catch (\Throwable $e) {
            $this->setStatus('Client Hello failed: ' . $e->getMessage());
        }

        // 2. Browse root
        $this->setStatus('Browsing root model tree...');
        $items = $this->browseLevel(NIL_UUID);
        $this->navStack[] = ['uuid' => NIL_UUID, 'name' => 'Xentara Root', 'items' => $items];
        $this->setStatus('Ready. Found ' . count($items) . ' top-level elements.');

        // 3. Main loop
        hideCursor();
        system('stty -icanon -echo');

        try {
            $this->draw();
            while (true) {
                // If disconnected, show overlay and wait for 'c' to reconnect or 'q' to quit
                if ($this->disconnected) {
                    $this->drawDisconnectedOverlay();
                    $key = $this->readKeyDisconnected();
                    if ($key === 'q') break;
                    if ($key === 'c') {
                        $this->reconnect();
                        $this->draw();
                    }
                    continue;
                }

                $key = $this->readKey();
                // Process any incoming subscription events
                if ($this->processEvents()) {
                    $this->drawDetailValues();
                }
                if ($key === null) continue;
                if ($key === 'q') break;
                $this->handleKey($key);
                $this->draw();
            }
        } finally {
            $this->cancelSubscription();
            system('stty icanon echo');
            showCursor();
            clearScreen();
            echo "Goodbye!\n";
        }
    }

    /**
     * Browse children of an element and return a normalized array.
     * Each child: ['key' => primaryKey, 'uuid' => uuidString, 'cat' => categoryInt]
     */
    private function browseLevel(string $uuid): array
    {
        try {
            $raw = $this->api->browse($uuid, 1);
            return normalizeBrowseEntries($raw);
        } catch (\Throwable $e) {
            if ($this->detectDisconnect($e)) return [];
            $this->setStatus('Browse error: ' . $e->getMessage());
            return [];
        }
    }

    /**
     * Read static attributes and subscribe to live attributes for an element.
     *
     * Static read: attributes 1 (name), 3 (type), 4 (category) — read once
     * Subscription: attributes 9 (quality), 11 (value) — pushed on change
     *
     * Any previous subscription is cancelled before creating a new one.
     */
    private function readDetail(string $uuid): void
    {
        // Cancel previous subscription
        $this->cancelSubscription();
        $this->detailUuid = $uuid;

        try {
            // Initial read for static attributes: 1=name, 3=type, 4=category
            $raw = $this->api->read($uuid, [1, 3, 4]);
            $this->detail = $raw;
        } catch (\Throwable $e) {
            $this->detail = [];
            if ($this->detectDisconnect($e)) return;
        }

        // Subscribe to live attributes: 9=quality, 11=value
        try {
            $subId = $this->api->subscribe($uuid, [9, 11]);
            $this->subscriptionId = $subId;
            $this->setStatus("Subscribed to live updates: {$subId}");
        } catch (\Throwable $e) {
            if ($this->detectDisconnect($e)) return;
            $this->setStatus('Subscribe error: ' . $e->getMessage());
        }
    }

    /** Cancel the active subscription (if any). Safe to call multiple times. */
    private function cancelSubscription(): void
    {
        if ($this->subscriptionId !== '') {
            try {
                $this->api->unsubscribe($this->subscriptionId);
            } catch (\Throwable $e) {
                // ignore unsubscribe errors
            }
            $this->subscriptionId = '';
        }
    }

    /**
     * Process event packets from the WebSocket event queue.
     * Events arrive via subscriptions and contain updated attribute values.
     *
     * Event format: [8, eventType, {0: timestamp, 1: Tag37(elementUUID), 2: {attrId: taggedValue}}]
     *
     * Tag 121 wraps successful values, Tag 122 wraps errors.
     * Only events matching our subscribed element UUID are processed.
     *
     * @return bool True if the detail pane was updated (caller should redraw values)
     */
    private function processEvents(): bool
    {
        $events = $this->ws->popEvents();
        if (empty($events)) return false;

        $updated = false;
        foreach ($events as $event) {
            // Event: [8, eventType, {0: timestamp, 1: elementUUID, 2: {attrId: tag121(val), ...}}]
            if (!is_array($event) || ($event[0] ?? -1) !== 8) continue;
            $params = $event[2] ?? [];
            if (!is_array($params)) continue;

            // Check element UUID matches our subscribed element
            $elemTag = $params[1] ?? null;
            if ($elemTag instanceof CborTag && $elemTag->tag === 37) {
                $eventUuid = bytesToUuid($elemTag->value->data);
                if ($eventUuid !== $this->detailUuid) continue;
            }

            // Merge attribute values into detail
            $attrValues = $params[2] ?? [];
            if (is_array($attrValues)) {
                foreach ($attrValues as $attrId => $val) {
                    $this->detail[$attrId] = $val;
                }
                $updated = true;
            }
        }
        return $updated;
    }

    /**
     * Check if an exception indicates a lost WebSocket connection.
     * If so, enter the disconnected state and return true.
     */
    private function detectDisconnect(\Throwable $e): bool
    {
        if (isConnectionLostMessage($e->getMessage())) {
            $this->disconnected = true;
            $this->subscriptionId = '';
            $this->setStatus('Disconnected: ' . $e->getMessage());
            return true;
        }
        return false;
    }

    private function setStatus(string $msg): void
    {
        $this->status = $msg;
    }

    private function currentLevel(): array
    {
        return end($this->navStack)['items'] ?? [];
    }

    /**
     * Handle a keyboard input and update application state.
     *
     * Keys:
     *   UP/DOWN    → move cursor, auto-scroll, read selected element
     *   ENTER      → drill into children (push navStack) or read if leaf
     *   BACKSPACE  → go up one level (pop navStack)
     *   r          → read/refresh attributes for current selection
     *   RESIZE     → recalculate terminal dimensions
     */
    private function handleKey(string $key): void
    {
        $items    = $this->currentLevel();
        $count    = count($items);
        $listH    = $this->rows - 6; // visible list rows

        switch ($key) {
            case 'UP':
                if ($this->cursor > 0) $this->cursor--;
                if ($this->cursor < $this->scroll) $this->scroll = $this->cursor;
                $this->readDetailSelected();
                break;
            case 'DOWN':
                if ($this->cursor < $count - 1) $this->cursor++;
                if ($this->cursor >= $this->scroll + $listH) $this->scroll = $this->cursor - $listH + 1;
                $this->readDetailSelected();
                break;
            case 'ENTER':
                if (isset($items[$this->cursor])) {
                    $sel  = $items[$this->cursor];
                    $sub  = $this->browseLevel($sel['uuid']);
                    if (count($sub) > 0) {
                        $this->cancelSubscription();
                        $this->navStack[] = ['uuid' => $sel['uuid'], 'name' => $sel['key'], 'items' => $sub];
                        $this->cursor = 0;
                        $this->scroll = 0;
                        $this->detail = [];
                        $this->detailUuid = '';
                        $this->setStatus("Entered: {$sel['key']}");
                    } else {
                        $this->readDetailSelected();
                        $this->setStatus("No children for: {$sel['key']}");
                    }
                }
                break;
            case 'BACKSPACE':
            case 'BS':
                if (count($this->navStack) > 1) {
                    $this->cancelSubscription();
                    array_pop($this->navStack);
                    $this->cursor = 0;
                    $this->scroll = 0;
                    $this->detail = [];
                    $this->detailUuid = '';
                    $name = end($this->navStack)['name'];
                    $this->setStatus("Back to: {$name}");
                }
                break;
            case 'r':
                $this->readDetailSelected();
                break;
            case 'w':
                $this->writeValueDialog();
                break;
            case 'RESIZE':
                [$this->cols, $this->rows] = termSize();
                break;
        }
    }

    private function readDetailSelected(): void
    {
        $items = $this->currentLevel();
        if (isset($items[$this->cursor])) {
            $this->readDetail($items[$this->cursor]['uuid']);
        }
    }

    /**
     * Show a write-value dialog overlay for the currently selected element.
     * Writes to attribute ID 11 (value). The user types a value and presses
     * Enter to send, or Escape to cancel.
     *
     * Value parsing:
     *   "true"/"false" → bool, integer strings → int, decimal strings → float,
     *   anything else → string
     */
    private function writeValueDialog(): void
    {
        $items = $this->currentLevel();
        $sel = $items[$this->cursor] ?? null;
        if (!$sel) {
            $this->setStatus('No element selected.');
            return;
        }

        // Only allow write if the element has a value attribute loaded
        if (empty($this->detail) || !isset($this->detail[11])) {
            $this->setStatus('No writable value attribute on this element. Select a data point first.');
            return;
        }

        $uuid = $sel['uuid'];
        $name = $sel['key'];
        if (str_contains($name, '.')) {
            $name = substr($name, strrpos($name, '.') + 1);
        }

        // Get current value for display
        $currentVal = '';
        if (isset($this->detail[11])) {
            $v = $this->detail[11];
            if ($v instanceof CborTag && $v->tag === 121) $v = $v->value;
            $currentVal = formatValue($v);
        }

        // Draw the write dialog overlay
        [$this->cols, $this->rows] = termSize();
        $boxW = min(60, $this->cols - 4);
        $boxH = 11;
        $startCol = max(1, (int)(($this->cols - $boxW) / 2));
        $startRow = max(1, (int)(($this->rows - $boxH) / 2));
        $inner = $boxW - 4;

        $input = '';
        $error = '';
        $needsRedraw = true;

        // Enable cursor for text input
        showCursor();

        while (true) {
            if ($needsRedraw) {
                // Draw box
                drawBox($startRow, $startCol, $boxW, $boxH, 'Write Value', YELLOW . BOLD);

                // Clear inner area
                for ($i = 0; $i < $boxH - 2; $i++) {
                    moveTo($startRow + 1 + $i, $startCol + 2);
                    echo str_repeat(' ', $inner);
                }

                $r = $startRow + 1;

                // Element name
                moveTo($r, $startCol + 2);
                echo FG_LABEL . 'Element: ' . RESET . WHITE . BOLD . $name . RESET;
                $r++;

                // Current value
                moveTo($r, $startCol + 2);
                echo FG_LABEL . 'Current: ' . RESET . FG_LIVE . ($currentVal !== '' ? $currentVal : GRAY . ITALIC . 'n/a') . RESET;
                $r++;

                // Separator
                moveTo($r, $startCol + 2);
                echo FG_BOX . str_repeat('─', $inner) . RESET;
                $r++;

                // Input prompt
                moveTo($r, $startCol + 2);
                echo WHITE . BOLD . 'New value: ' . RESET . CYAN . $input . RESET;
                // Clear rest of line after input
                $inputVisLen = 11 + mb_strlen($input);
                echo str_repeat(' ', max(0, $inner - $inputVisLen));
                $r++;

                // Error message (if any)
                moveTo($r, $startCol + 2);
                if ($error !== '') {
                    echo RED . $error . RESET;
                    echo str_repeat(' ', max(0, $inner - mb_strlen(preg_replace('/\033\[[0-9;]*m/', '', $error))));
                } else {
                    echo str_repeat(' ', $inner);
                }
                $r += 2;

                // Key hints
                moveTo($r, $startCol + 2);
                echo BOLD . WHITE . '↵' . RESET . GRAY . ' send    '
                   . BOLD . WHITE . 'Esc' . RESET . GRAY . ' cancel' . RESET;

                $needsRedraw = false;
            }

            // Position cursor at end of input
            moveTo($startRow + 4, $startCol + 2 + 11 + mb_strlen($input));

            // Read a keypress (blocking on STDIN only)
            $reads = [STDIN];
            $w = null;
            $e = null;
            $ready = @stream_select($reads, $w, $e, 0, 200000);

            // Keep draining WebSocket to stay alive
            try {
                $this->ws->drainFrames();
            } catch (\Throwable $ex) {
                $this->disconnected = true;
                $this->subscriptionId = '';
                hideCursor();
                return;
            }

            if ($ready === false || $ready === 0) continue;
            if (!in_array(STDIN, $reads, true)) continue;

            stream_set_blocking(STDIN, false);
            $c = fread(STDIN, 1);
            if ($c === false || $c === '') { stream_set_blocking(STDIN, true); continue; }

            // Escape key → cancel
            if ($c === "\033") {
                $seq = fread(STDIN, 6);
                stream_set_blocking(STDIN, true);
                if ($seq === '' || $seq === false) {
                    // Plain Escape pressed
                    hideCursor();
                    $this->setStatus('Write cancelled.');
                    return;
                }
                // Ignore arrow keys etc. inside the dialog
                continue;
            }
            stream_set_blocking(STDIN, true);

            // Enter → submit
            if ($c === "\n" || $c === "\r") {
                if ($input === '') {
                    $error = 'Value cannot be empty.';
                    $needsRedraw = true;
                    continue;
                }
                // Parse the input value
                $writeVal = parseWriteValue($input);

                hideCursor();
                try {
                    $this->api->write($uuid, 11, $writeVal);
                    $this->setStatus("Value written: {$input}");
                    // Refresh detail to see updated value
                    $this->readDetail($uuid);
                } catch (\Throwable $ex) {
                    if ($this->detectDisconnect($ex)) return;
                    $this->setStatus('Write failed: ' . $ex->getMessage());
                }
                return;
            }

            // Backspace → delete last character
            if ($c === "\x7f" || $c === "\x08") {
                if ($input !== '') {
                    $input = mb_substr($input, 0, -1);
                }
                $error = '';
                $needsRedraw = true;
                continue;
            }

            // Printable characters → append to input
            if (ord($c) >= 32 && ord($c) < 127) {
                $input .= $c;
                $error = '';
                $needsRedraw = true;
            }
        }
    }

    // parseWriteValue() now lives in src/XentaraClient.php.

    private function draw(): void
    {
        [$this->cols, $this->rows] = termSize();
        echo ESC . "[H";

        $leftW  = min((int)($this->cols * 0.38), 50);
        $rightW = $this->cols - $leftW;
        $listH  = $this->rows - 4;

        // ── Title bar ──────────────────────────────────────────────────────
        moveTo(1, 1);
        $pathParts = array_column($this->navStack, 'name');
        $path = implode(GRAY . ' › ' . WHITE, $pathParts);
        $liveTag = $this->subscriptionId !== '' ? (FG_LIVE . ' ● LIVE') : (GRAY . ' ○ idle');
        echo BG_TITLE . BOLD . CYAN . "  ⚡ Xentara TUI  " . RESET . BG_TITLE . WHITE . $path . '  ' . $liveTag . RESET . BG_TITLE;
        $visTitle = 18 + mb_strlen(implode(' › ', $pathParts)) + 2 + ($this->subscriptionId !== '' ? 6 : 6);
        echo str_repeat(' ', max(0, $this->cols - $visTitle)) . RESET;

        // ── Left pane: model tree ──────────────────────────────────────────
        drawBox(2, 1, $leftW, $listH + 2, 'Model Tree', CYAN . BOLD);
        $items   = $this->currentLevel();
        $visible = array_slice($items, $this->scroll, $listH);
        foreach ($visible as $i => $item) {
            $abs      = $i + $this->scroll;
            $selected = ($abs === $this->cursor);
            $icon     = categoryIcon($item['cat']);
            $catColor = categoryColor($item['cat']);
            $name = $item['key'];
            if (str_contains($name, '.')) {
                $name = substr($name, strrpos($name, '.') + 1);
            }
            if ($selected) {
                $label = $icon . ' ' . WHITE . $name;
            } else {
                $label = $icon . ' ' . $catColor . $name . RESET;
            }
            drawLine(3 + $i, 1, $leftW, $label, $selected);
        }
        // Clear remaining list rows
        for ($i = count($visible); $i < $listH; $i++) {
            moveTo(3 + $i, 2);
            echo str_repeat(' ', $leftW - 2);
        }
        // Scroll bar
        $totalItems = count($items);
        if ($totalItems > $listH && $listH > 0) {
            $barH = max(1, (int)($listH * $listH / $totalItems));
            $barTop = (int)($this->scroll * ($listH - $barH) / max(1, $totalItems - $listH));
            for ($i = 0; $i < $listH; $i++) {
                moveTo(3 + $i, $leftW - 1);
                echo ($i >= $barTop && $i < $barTop + $barH) ? (FG_BOX . '▐' . RESET) : ' ';
            }
        }

        // ── Right pane: element detail ─────────────────────────────────────
        drawBox(2, $leftW + 1, $rightW, $listH + 2, 'Element Detail', YELLOW . BOLD);
        $sel  = $items[$this->cursor] ?? null;
        $rCol = $leftW + 3;
        $rW   = $rightW - 4;
        $row  = 3;

        if ($sel) {
            $catColor = categoryColor($sel['cat']);
            // Element name with icon
            moveTo($row, $rCol);
            echo categoryIcon($sel['cat']) . ' ' . BOLD . WHITE . $sel['key'] . RESET;
            echo str_repeat(' ', max(0, $rW - mb_strlen($sel['key']) - 2));
            $row++;

            // Separator
            moveTo($row, $rCol);
            echo FG_BOX . str_repeat('─', $rW) . RESET;
            $row++;

            // UUID
            moveTo($row, $rCol);
            echo FG_LABEL . 'UUID      ' . RESET . GRAY . $sel['uuid'] . RESET;
            echo str_repeat(' ', max(0, $rW - 10 - 36));
            $row++;

            // Category
            moveTo($row, $rCol);
            $catName = elementCategory($sel['cat']);
            echo FG_LABEL . 'Category  ' . RESET . $catColor . $catName . RESET;
            echo str_repeat(' ', max(0, $rW - 10 - mb_strlen($catName)));
            $row++;
            $row++; // blank line

            if (!empty($this->detail)) {
                // Section header
                moveTo($row, $rCol);
                $liveIcon = $this->subscriptionId !== '' ? (FG_LIVE . ' ●' . RESET) : '';
                echo BOLD . YELLOW . '▸ Attributes' . $liveIcon . RESET;
                echo str_repeat(' ', max(0, $rW - 14));
                $row++;

                moveTo($row, $rCol);
                echo FG_BOX . str_repeat('·', min(30, $rW)) . RESET;
                echo str_repeat(' ', max(0, $rW - min(30, $rW)));
                $row++;

                foreach ($this->detail as $attrId => $val) {
                    if ($row >= $this->rows - 2) break;
                    if ($val instanceof CborTag && $val->tag === 122) continue;
                    $name = attrName((int)$attrId);
                    moveTo($row, $rCol);
                    echo str_repeat(' ', $rW);
                    moveTo($row, $rCol);
                    if ($attrId === 9) {
                        $rawQ = ($val instanceof CborTag && $val->tag === 121) ? $val->value : $val;
                        echo FG_LABEL . sprintf('%-12s', $name) . RESET . '  ' . qualityBadge((int)$rawQ);
                    } else {
                        echo FG_LABEL . sprintf('%-12s', $name) . RESET . '  ' . colorValue($val);
                    }
                    $row++;
                }
            } else {
                moveTo($row, $rCol);
                echo GRAY . ITALIC . 'Select an element and press ' . WHITE . 'r' . GRAY . ' to read attributes' . RESET;
                echo str_repeat(' ', max(0, $rW - 48));
            }
            // Clear remaining rows in detail pane
            for (; $row < 2 + $listH + 1; $row++) {
                moveTo($row, $rCol);
                echo str_repeat(' ', $rW);
            }
        } else {
            moveTo($row, $rCol);
            echo GRAY . '(no item selected)' . RESET;
            echo str_repeat(' ', max(0, $rW - 18));
        }

        // ── Status bar ─────────────────────────────────────────────────────
        moveTo($this->rows - 1, 1);
        $keys = BOLD . WHITE . '↑↓' . RESET . BG_STATUS . GRAY . ' nav  '
              . BOLD . WHITE . '↵' . RESET . BG_STATUS . GRAY . ' enter  '
              . BOLD . WHITE . '⌫' . RESET . BG_STATUS . GRAY . ' back  '
              . BOLD . WHITE . 'r' . RESET . BG_STATUS . GRAY . ' read  '
              . BOLD . WHITE . 'w' . RESET . BG_STATUS . GRAY . ' write  '
              . BOLD . WHITE . 'q' . RESET . BG_STATUS . GRAY . ' quit';
        $status = mb_substr($this->status, 0, (int)($this->cols / 2));
        echo BG_STATUS . FG_LIVE . ' ' . $status . RESET . BG_STATUS;
        $visStatus = mb_strlen($status) + 1;
        echo str_repeat(' ', max(0, $this->cols - $visStatus - 51));
        echo $keys . ' ' . RESET;
    }

    /**
     * Attempt to reconnect to Xentara after a connection loss.
     * Re-establishes the WebSocket connection, sends Client Hello,
     * re-browses the current navigation path, and re-subscribes
     * to the previously selected element's live attributes.
     */
    private function reconnect(): void
    {
        $this->setStatus('Reconnecting...');
        $this->drawDisconnectedOverlay('Reconnecting...');

        try {
            $this->ws->disconnect();
            $this->ws->connect($this->connHost, $this->connPort, $this->connUser, $this->connPass);
            $this->api->clientHello();
        } catch (\Throwable $e) {
            $this->setStatus('Reconnect failed: ' . $e->getMessage());
            return; // stay in disconnected state
        }

        // Connection restored
        $this->disconnected = false;
        $this->subscriptionId = '';

        // Re-browse the current navigation path from root
        $uuids = array_column($this->navStack, 'uuid');
        $names = array_column($this->navStack, 'name');
        $this->navStack = [];

        foreach ($uuids as $i => $uuid) {
            try {
                $items = $this->browseLevel($uuid);
                $this->navStack[] = ['uuid' => $uuid, 'name' => $names[$i], 'items' => $items];
            } catch (\Throwable $e) {
                // If re-browse fails partway, stop at the last successful level
                break;
            }
        }

        // If nothing could be browsed, fall back to root
        if (empty($this->navStack)) {
            $items = $this->browseLevel(NIL_UUID);
            $this->navStack[] = ['uuid' => NIL_UUID, 'name' => 'Xentara Root', 'items' => $items];
            $this->cursor = 0;
            $this->scroll = 0;
        }

        // Clamp cursor to current level
        $count = count($this->currentLevel());
        if ($this->cursor >= $count) $this->cursor = max(0, $count - 1);

        // Re-read detail and re-subscribe for the selected element
        $this->detail = [];
        $this->detailUuid = '';
        $this->readDetailSelected();

        $this->setStatus('Reconnected successfully.');
    }

    /**
     * Draw a centered overlay box showing the disconnected state.
     * Displayed on top of the existing TUI when the connection is lost.
     */
    private function drawDisconnectedOverlay(string $message = ''): void
    {
        [$this->cols, $this->rows] = termSize();
        $boxW = 52;
        $boxH = 9;
        $startCol = max(1, (int)(($this->cols - $boxW) / 2));
        $startRow = max(1, (int)(($this->rows - $boxH) / 2));

        // Box border
        drawBox($startRow, $startCol, $boxW, $boxH, 'Connection Lost', RED . BOLD);

        $inner = $boxW - 4;
        $r = $startRow + 1;

        // Blank inner rows
        for ($i = 0; $i < $boxH - 2; $i++) {
            moveTo($startRow + 1 + $i, $startCol + 2);
            echo str_repeat(' ', $inner);
        }

        if ($message !== '') {
            moveTo($r + 1, $startCol + 2);
            $vis = mb_strlen(preg_replace('/\033\[[0-9;]*m/', '', $message));
            $pad = max(0, (int)(($inner - $vis) / 2));
            echo str_repeat(' ', $pad) . YELLOW . BOLD . $message . RESET;
        } else {
            moveTo($r, $startCol + 2);
            echo RED . BOLD . '  ✗ ' . RESET . WHITE . 'Xentara connection was lost.' . RESET;

            moveTo($r + 2, $startCol + 2);
            echo GRAY . '  The Xentara instance may have stopped.' . RESET;
            moveTo($r + 3, $startCol + 2);
            echo GRAY . '  Restart Xentara, then press ' . WHITE . BOLD . 'c' . RESET . GRAY . ' to reconnect.' . RESET;

            moveTo($r + 5, $startCol + 2);
            echo BOLD . WHITE . '  c' . RESET . GRAY . ' reconnect    ' . BOLD . WHITE . 'q' . RESET . GRAY . ' quit' . RESET;
        }
    }

    /**
     * Minimal key reader for the disconnected state.
     * Only listens to STDIN (no WebSocket), waits up to 500ms.
     */
    private function readKeyDisconnected(): ?string
    {
        $reads = [STDIN];
        $w = null;
        $e = null;
        $ready = @stream_select($reads, $w, $e, 0, 500000);
        if ($ready === false || $ready === 0) return null;
        if (!in_array(STDIN, $reads, true)) return null;

        stream_set_blocking(STDIN, false);
        $c = fread(STDIN, 1);
        stream_set_blocking(STDIN, true);
        if ($c === false || $c === '') return null;
        return $c;
    }

    /** Redraw only the attribute values in the right pane (no full redraw) */
    private function drawDetailValues(): void
    {
        $leftW  = min((int)($this->cols * 0.38), 50);
        $rightW = $this->cols - $leftW;
        $items  = $this->currentLevel();
        $sel    = $items[$this->cursor] ?? null;
        if (!$sel || empty($this->detail)) return;

        $rCol = $leftW + 3;
        $rW   = $rightW - 4;
        // Values start after: name(3) + sep(4) + uuid(5) + cat(6) + blank(7) + header(8) + dots(9) → row 10
        $row = 10;
        foreach ($this->detail as $attrId => $val) {
            if ($row >= $this->rows - 2) break;
            if ($val instanceof CborTag && $val->tag === 122) continue;
            $name = attrName((int)$attrId);
            moveTo($row, $rCol);
            echo str_repeat(' ', $rW);
            moveTo($row, $rCol);
            if ($attrId === 9) {
                $rawQ = ($val instanceof CborTag && $val->tag === 121) ? $val->value : $val;
                echo FG_LABEL . sprintf('%-12s', $name) . RESET . '  ' . qualityBadge((int)$rawQ);
            } else {
                echo FG_LABEL . sprintf('%-12s', $name) . RESET . '  ' . colorValue($val);
            }
            $row++;
        }
    }

    /**
     * Read a single keypress from STDIN using non-blocking I/O.
     *
     * Uses stream_select() to multiplex between STDIN and the WebSocket
     * socket with a 200ms timeout. This ensures:
     *   - Server pings are replied to even when the user isn't pressing keys
     *   - Subscription events are processed promptly
     *   - The UI remains responsive
     *
     * Arrow keys arrive as 3-byte escape sequences: ESC [ A/B/C/D
     *
     * @return string|null Key name ('UP','DOWN','ENTER','BACKSPACE','q', etc.) or null if no input
     */
    private function readKey(): ?string
    {
        // Multiplex STDIN + WebSocket socket so we don't block on keyboard
        // input while the server is trying to ping us or push events
        $reads = [STDIN];
        $wsSocket = $this->ws->getSocket();
        if ($wsSocket) $reads[] = $wsSocket;
        $w = null;
        $e = null;
        $ready = @stream_select($reads, $w, $e, 0, 200000); // 200ms timeout

        // Always drain WebSocket frames (handles pings)
        try {
            $this->ws->drainFrames();
        } catch (\Throwable $ex) {
            // Connection lost — enter disconnected state
            $this->disconnected = true;
            $this->subscriptionId = '';
            $this->setStatus('Disconnected: ' . $ex->getMessage());
            return null;
        }

        if ($ready === false || $ready === 0) return null;
        if (!in_array(STDIN, $reads, true)) return null;

        stream_set_blocking(STDIN, false);
        $c = fread(STDIN, 1);
        if ($c === false || $c === '') { stream_set_blocking(STDIN, true); return null; }
        if ($c === "\033") {
            $seq = fread(STDIN, 6);
            stream_set_blocking(STDIN, true);
            if ($seq === '[A') return 'UP';
            if ($seq === '[B') return 'DOWN';
            if ($seq === '[C') return 'RIGHT';
            if ($seq === '[D') return 'LEFT';
            return 'ESC';
        }
        stream_set_blocking(STDIN, true);
        if ($c === "\n" || $c === "\r") return 'ENTER';
        if ($c === "\x7f" || $c === "\x08") return 'BACKSPACE';
        return $c;
    }
}

// ─── Entrypoint ───────────────────────────────────────────────────────────────
// Everything above is class/function definitions. Execution starts here.
// 1. Connect to Xentara via WebSocket (SSL)
// 2. Create API wrapper and TUI App
// 3. Run the interactive TUI loop
// 4. Disconnect cleanly on exit

// ASCII art banner
echo CYAN . BOLD . "
  ██╗  ██╗███████╗███╗   ██╗████████╗ █████╗ ██████╗  █████╗
  ╚██╗██╔╝██╔════╝████╗  ██║╚══██╔══╝██╔══██╗██╔══██╗██╔══██╗
   ╚███╔╝ █████╗  ██╔██╗ ██║   ██║   ███████║██████╔╝███████║
   ██╔██╗ ██╔══╝  ██║╚██╗██║   ██║   ██╔══██║██╔══██╗██╔══██║
  ██╔╝ ██╗███████╗██║ ╚████║   ██║   ██║  ██║██║  ██║██║  ██║
  ╚═╝  ╚═╝╚══════╝╚═╝  ╚═══╝   ╚═╝   ╚═╝  ╚═╝╚═╝  ╚═╝╚═╝  ╚═╝
" . RESET . GRAY . "  Terminal User Interface" . RESET . "\n\n";

echo CYAN . "Connecting to wss://{$host}:{$port} as {$user}..." . RESET . "\n";

$ws  = new XentaraWsClient();
$ws->setDebug($debug);

// Show step-by-step connection progress
$ws->onStatus(function (string $msg) {
    echo GRAY . "  ▸ " . $msg . RESET . "\n";
});

// Licence check (localhost only)
if (isLocalhost($host)) {
    $licDir = findXentaraLicenceDir();
    if ($licDir === null) {
        echo YELLOW . BOLD . "\n⚠  No Xentara licence found.\n" . RESET;
        echo GRAY . "  Searched:\n";
        echo "    ~/.local/share/xentara/licence\n";
        echo "    /usr/local/share/xentara/licence\n";
        echo "    /usr/share/xentara/licence\n" . RESET;
        $nodeId = getXentaraNodeId();
        if ($nodeId !== null) {
            echo "\n" . CYAN . "  Get a free trial licence at:\n";
            echo BOLD . "  https://try.xentara.io/?id=" . rawurlencode($nodeId) . RESET . "\n\n";
        } else {
            echo "\n" . CYAN . "  Get a free trial licence at: " . BOLD . "https://try.xentara.io" . RESET . "\n";
            echo GRAY . "  (Could not read node ID — /usr/bin/xentara-licence-id not found)\n" . RESET . "\n";
        }
        exit(1);
    }
}

try {
    $ws->connect($host, $port, $user, $pass);
} catch (\Throwable $e) {
    echo RED . "\n✗ Connection failed:\n  " . $e->getMessage() . RESET . "\n";
    exit(1);
}

echo GREEN . "Connected!" . RESET . "\n";

$api = new XentaraApi($ws);
$app = new App($api, $ws, $host, $port, $user, $pass);

try {
    $app->run();
} finally {
    $ws->disconnect();
}

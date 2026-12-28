#!/bin/bash
# Run as root, after setup-batch2.sh
set -e
cd /var/www/vichan
[ -f inc/settings-load.php ] || { echo "Run setup-batch2.sh first"; exit 1; }
[ -f inc/visible-boards.php ] || { echo "Run setup-topbar.sh first"; exit 1; }
[ -s /var/www/vichan_data/access.key ] || head -c 32 /dev/urandom | base64 > /var/www/vichan_data/access.key
chown www-data:www-data /var/www/vichan_data/access.key

# Capcodes replace tripcodes on the settings page
sed -i "s/'trips' => (string)(\$_POST\['trips'\] ?? ''),/'capcodes' => (string)(\$_POST['capcodes'] ?? ''),/" inc/mod/sitesettings.php
sed -i 's#<p>Admin tripcodes.*</p>#<p>Admin capcodes, one per line: Name =\&gt; colour<br><textarea name="capcodes" rows="4" cols="40">{{ s.capcodes|e }}</textarea></p>#' templates/mod/site_settings.html
sed -i 's#Who can post, one per line#Restricted boards (read and post), one per line#' templates/mod/site_settings.html

cat > inc/board-access.php << 'EOF'
<?php
// Rank needed to read a board: 0 public, 1 janitor, 2 mod, 3 admin
function board_need($uri) {
    $s = json_decode((string)@file_get_contents('/var/www/vichan_data/settings.json'), true) ?: [];
    $ranks = ['janitor' => 1, 'mod' => 2, 'admin' => 3];
    foreach (preg_split('/\R/', $s['restrict'] ?? '') as $line) {
        $p = preg_split('/\s+/', trim($line));
        if (count($p) === 2 && strcasecmp(trim($p[0], '/'), $uri) === 0) return $ranks[strtolower($p[1])] ?? 3;
    }
    return 0;
}

function board_sign($data) {
    return hash_hmac('sha256', $data, file_get_contents('/var/www/vichan_data/access.key'));
}

function board_can_read($uri) {
    $need = board_need($uri);
    if ($need === 0) return true;
    $p = explode('.', (string)($_COOKIE['boardaccess'] ?? ''));
    return count($p) === 3 && (int)$p[1] >= time()
        && hash_equals(board_sign("$p[0].$p[1]"), $p[2]) && (int)$p[0] >= $need;
}
EOF

cat > board-auth.php << 'EOF'
<?php
// Asked by nginx before it serves a file from a board folder
require 'inc/board-access.php';
$uri = (string)($_SERVER['BOARD'] ?? '');
if (!board_can_read($uri)) { http_response_code(403); exit; }
if (board_need($uri)) header('X-Board-Cache: private, no-store');
http_response_code(204);
EOF

cat > inc/settings-load.php << 'EOF'
<?php
require_once __DIR__ . '/board-access.php';
global $board;
$site = json_decode((string)@file_get_contents('/var/www/vichan_data/settings.json'), true) ?: [];
if (($board['uri'] ?? '') === 'b') $config['max_pages'] = max(1, (int)($site['b_pages'] ?? 40));

foreach (preg_split('/\R/', $site['capcodes'] ?? '') as $line) {
    if (!preg_match('/^\s*([A-Za-z0-9 ]{1,20}?)\s*=>\s*(#[0-9a-fA-F]{3,6}|[a-zA-Z]+)\s*$/', $line, $m)) continue;
    $config['mod']['capcode'][ADMIN][] = $m[1];
    $config['custom_capcode'][$m[1]] = ['<span class="capcode" style="color:' . $m[2] . '">## %s</span>', "color:$m[2]", "color:$m[2]"];
}

// Give logged-in staff a signed pass for restricted boards
if (basename($_SERVER['SCRIPT_NAME'] ?? '') === 'mod.php') {
    header_register_callback(function () {
        global $mod;
        if (empty($mod['type'])) return;
        $rank = $mod['type'] >= ADMIN ? 3 : ($mod['type'] >= MOD ? 2 : ($mod['type'] >= JANITOR ? 1 : 0));
        $data = $rank . '.' . (time() + 43200);
        setcookie('boardaccess', $data . '.' . board_sign($data),
            ['expires' => time() + 43200, 'path' => '/', 'secure' => true, 'httponly' => true, 'samesite' => 'Lax']);
    });
}

event_handler('post', function ($post) {
    global $board, $mod;
    $need = board_need($board['uri']);
    if (!$need) return;
    $levels = [1 => JANITOR, 2 => MOD, 3 => ADMIN];
    if (empty($post->mod) || $mod['type'] < $levels[$need]) return 'Posting on this board is restricted.';
});
EOF

cat > inc/visible-boards.php << 'EOF'
<?php
require_once __DIR__ . '/board-access.php';
$secret = @file('/var/www/vichan_data/secret_boards.txt', FILE_IGNORE_NEW_LINES) ?: [];
$secret = array_map(fn($s) => trim($s, " \t\r/"), $secret);
return array_values(array_filter(listBoards(),
    fn($b) => !in_array($b['uri'], $secret, true) && board_can_read($b['uri'])));
EOF

if [ -f catalog.php ] && ! grep -q "board_can_read" catalog.php; then
    sed -i "/^\$boards = \$only === ''/a require_once 'inc/board-access.php';\\nif (\$only !== '' \&\& !board_can_read(\$only)) { http_response_code(403); die('Restricted.'); }" catalog.php
fi

for f in board-auth.php inc/board-access.php inc/settings-load.php inc/visible-boards.php inc/mod/sitesettings.php; do
    php -l "$f"
done

cat > /etc/nginx/snippets/board-auth.conf << 'EOF'
location ~ "^/([^/]+)/(?!.*\.php)(?:(?:src|thumb|res)/.*|[^/]*\.(?:html|json|rss))?$" {
    set $bname $1;
    auth_request /_board_auth;
    auth_request_set $bcache $upstream_http_x_board_cache;
    add_header Cache-Control $bcache;
}
location = /_board_auth {
    internal;
    include fastcgi_params;
    fastcgi_param SCRIPT_FILENAME $document_root/board-auth.php;
    fastcgi_param BOARD $bname;
    fastcgi_param CONTENT_LENGTH "";
    fastcgi_pass_request_body off;
    fastcgi_pass unix:/var/run/php/php8.4-fpm.sock;
}
EOF

site=$(grep -Rl "server_name soyteen.party" /etc/nginx/sites-enabled /etc/nginx/conf.d | head -n 1)
[ -n "$site" ] || { echo "Could not find the nginx site file"; exit 1; }
site=$(readlink -f "$site")
cp "$site" /root/nginx-site.bak
grep -q "snippets/board-auth.conf" "$site" || sed -i "/server_name soyteen.party/a\\    include snippets/board-auth.conf;" "$site"
if ! nginx -t; then
    cp /root/nginx-site.bak "$site"
    echo "nginx change undone; restricted boards are NOT protected"
    exit 1
fi
systemctl restart php8.4-fpm
if systemctl is-active -q nginx; then systemctl reload nginx; fi
echo "Done. Purge the Cloudflare cache, then log in again."

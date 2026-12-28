#!/bin/bash
# Run as root. Admin page at mod.php?/site-settings
set -e
cd /var/www/vichan
cp mod.php /root/mod.php.bak
cp inc/bans.php /root/bans.php.bak
cp inc/instance-config.php /root/instance-config.php.bak

mkdir -p /var/www/vichan_data
touch /var/www/vichan_data/secret_boards.txt
[ -s /var/www/vichan_data/settings.json ] || echo '{"b_pages":40,"restrict":"","trips":""}' > /var/www/vichan_data/settings.json
chown -R www-data:www-data /var/www/vichan_data

cat > inc/mod/sitesettings.php << 'EOF'
<?php
function site_settings_admin() {
    global $mod;
    if ($mod['type'] < ADMIN) error('Admins only.');
}

function mod_site_settings(Vichan\Context $ctx) {
    site_settings_admin();
    $s = json_decode(file_get_contents('/var/www/vichan_data/settings.json'), true);
    mod_page('Site settings', 'mod/site_settings.html', [
        's' => $s,
        'unlisted' => (string)file_get_contents('/var/www/vichan_data/secret_boards.txt'),
        'token' => make_secure_link_token('site-settings/save'),
    ]);
}

function mod_site_settings_save(Vichan\Context $ctx) {
    site_settings_admin();
    $s = [
        'b_pages' => max(1, (int)($_POST['b_pages'] ?? 40)),
        'restrict' => (string)($_POST['restrict'] ?? ''),
        'trips' => (string)($_POST['trips'] ?? ''),
    ];
    file_put_contents('/var/www/vichan_data/settings.json', json_encode($s), LOCK_EX);
    file_put_contents('/var/www/vichan_data/secret_boards.txt', (string)($_POST['unlisted'] ?? ''), LOCK_EX);
    header('Location: ?/site-settings', true, 303);
}
EOF

cat > templates/mod/site_settings.html << 'EOF'
<form method="post" action="?/site-settings/save" style="text-align:center">
  <input type="hidden" name="token" value="{{ token|e }}">
  <p>/b/ page limit (threads pushed past it are deleted)<br><input type="number" min="1" name="b_pages" value="{{ s.b_pages|e }}"></p>
  <p>Unlisted boards, one name per line<br><textarea name="unlisted" rows="4" cols="40">{{ unlisted|e }}</textarea></p>
  <p>Who can post, one per line: board janitor, mod or admin<br><textarea name="restrict" rows="4" cols="40">{{ s.restrict|e }}</textarea></p>
  <p>Admin tripcodes, one per line: ##password =&gt; shown text<br><textarea name="trips" rows="4" cols="40">{{ s.trips|e }}</textarea></p>
  <input type="submit" value="Save">
</form>
EOF

cat > inc/settings-load.php << 'EOF'
<?php
global $board;
$site = json_decode((string)@file_get_contents('/var/www/vichan_data/settings.json'), true) ?: [];
if (($board['uri'] ?? '') === 'b') $config['max_pages'] = max(1, (int)($site['b_pages'] ?? 40));

foreach (preg_split('/\R/', $site['trips'] ?? '') as $line) {
    $p = array_map('trim', explode('=>', $line, 2));
    if (count($p) === 2 && str_starts_with($p[0], '#')) $config['custom_tripcode'][$p[0]] = $p[1];
}

event_handler('post', function ($post) {
    global $board, $mod;
    $site = json_decode((string)@file_get_contents('/var/www/vichan_data/settings.json'), true) ?: [];
    foreach (preg_split('/\R/', $site['restrict'] ?? '') as $line) {
        $p = preg_split('/\s+/', trim($line));
        if (count($p) !== 2 || trim($p[0], '/') !== $board['uri']) continue;
        $levels = ['janitor' => JANITOR, 'mod' => MOD, 'admin' => ADMIN];
        $need = $levels[strtolower($p[1])] ?? ADMIN;
        if (empty($post->mod) || $mod['type'] < $need) return 'Posting on this board is restricted.';
    }
});
EOF

# Range bans: admins only
php << 'EOF'
<?php
$f = 'inc/bans.php';
$code = file_get_contents($f);
if (strpos($code, 'RANGE BAN CHECK') === false) {
    $check = "\n        // RANGE BAN CHECK\n        global \$mod;\n        if (strpbrk((string)\$mask, '/*') !== false && isset(\$mod['type']) && \$mod['type'] < ADMIN) error('Only admins can range ban.');\n";
    $code = preg_replace_callback('/function\s+new_ban\s*\(\s*\$mask\b[^{]*\{/', fn($m) => $m[0] . $check, $code, 1, $n);
    if ($n !== 1) { echo "WARNING: could not add the range ban check\n"; exit; }
    file_put_contents($f, $code);
}
EOF

if ! grep -q "inc/mod/sitesettings.php" mod.php; then
    sed -i "\#require_once 'inc/mod/mediaqueue.php';#a require_once 'inc/mod/sitesettings.php';" mod.php
    sed -i "\#'/media-queue' *=>#i\\  '/site-settings' => 'site_settings',\\n  '/site-settings/save' => 'secure_POST site_settings_save'," mod.php
fi

if ! grep -q "site-settings" templates/mod/dashboard.html; then
    sed -i 's#<li><a href="?/media-queue">Media queue</a></li>#&\n    <li><a href="?/site-settings">Site settings</a></li>#' templates/mod/dashboard.html
fi

sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php
if ! grep -q "settings-load.php" inc/instance-config.php; then
    printf "\nrequire __DIR__ . '/settings-load.php';\n" >> inc/instance-config.php
fi

for f in mod.php inc/bans.php inc/mod/sitesettings.php inc/settings-load.php inc/instance-config.php; do
    php -l "$f"
done
grep -n "site.settings" mod.php
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

#!/bin/bash
# Run as root. Adds an admin page at mod.php?/wordfilters
set -e
cd /var/www/vichan

cp mod.php /root/mod.php.bak
cp inc/instance-config.php /root/instance-config.php.bak

# Data lives outside the web root
mkdir -p /var/www/vichan_data
touch /var/www/vichan_data/wordfilters.txt
chown -R www-data:www-data /var/www/vichan_data

cat > inc/mod/wordfilters.php << 'EOF'
<?php
define('WORDFILTER_FILE', '/var/www/vichan_data/wordfilters.txt');

function mod_wordfilters(Vichan\Context $ctx) {
    global $mod;
    if ($mod['type'] < ADMIN) error('Admins only.');
    mod_page('Wordfilters', 'mod/wordfilters.html', [
        'list' => (string)file_get_contents(WORDFILTER_FILE),
        'token' => make_secure_link_token('wordfilters/save'),
    ]);
}

function mod_wordfilters_save(Vichan\Context $ctx) {
    global $mod;
    if ($mod['type'] < ADMIN) error('Admins only.');
    if (file_put_contents(WORDFILTER_FILE, (string)($_POST['list'] ?? ''), LOCK_EX) === false)
        error('Could not save the filters.');
    header('Location: ?/wordfilters', true, 303);
}
EOF

cat > templates/mod/wordfilters.html << 'EOF'
<form method="post" action="?/wordfilters/save" style="text-align:center">
  <p>One per line. <b>word =&gt; replacement</b> swaps the word. A line with only a word blocks the post.</p>
  <input type="hidden" name="token" value="{{ token|e }}">
  <textarea name="list" rows="20" cols="60">{{ list|e }}</textarea><br>
  <input type="submit" value="Save filters">
</form>
EOF

cat > inc/wordfilters-load.php << 'EOF'
<?php
$lines = @file('/var/www/vichan_data/wordfilters.txt', FILE_IGNORE_NEW_LINES) ?: [];
foreach ($lines as $line) {
    $parts = array_map('trim', explode('=>', $line, 2));
    if ($parts[0] === '') continue;
    if (isset($parts[1])) {
        $config['wordfilters'][] = [$parts[0], $parts[1]];
    } else {
        $config['filters'][] = [
            'condition' => ['body' => '/' . preg_quote($parts[0], '/') . '/iu'],
            'action' => 'reject',
            'message' => 'Your post was blocked by a filter.',
        ];
    }
}
EOF

if ! grep -q "inc/mod/wordfilters.php" mod.php; then
    sed -i "\#require_once 'inc/mod/mediaqueue.php';#a require_once 'inc/mod/wordfilters.php';" mod.php
    sed -i "\#'/media-queue' *=>#i\\  '/wordfilters' => 'wordfilters',\\n  '/wordfilters/save' => 'secure_POST wordfilters_save'," mod.php
fi

if ! grep -q "wordfilters-load.php" inc/instance-config.php; then
    printf "\nrequire __DIR__ . '/wordfilters-load.php';\n" >> inc/instance-config.php
fi

for f in mod.php inc/instance-config.php inc/mod/wordfilters.php inc/wordfilters-load.php; do
    php -l "$f"
done
grep -n "wordfilters" mod.php
systemctl restart php8.4-fpm
echo "Done."

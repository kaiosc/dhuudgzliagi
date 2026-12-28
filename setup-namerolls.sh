#!/bin/bash
# Run as root.
set -e
cd /var/www/vichan
cp inc/instance-config.php /root/instance-config.php.bak

cat > inc/namerolls.php << 'EOF'
<?php
event_handler('post', function ($post) {
    global $board;
    if (!empty($post->mod)) return; // mods keep their own names
    // On /pol/ a typed name is kept
    if ($board['uri'] === 'pol' && trim($_POST['name'] ?? '') !== '') return;

    $names = ['A24', 'Alicia', 'Amerimutt', 'Bobson', 'brandon', 'Cobson', 'Euromutt',
              'Feraljak', 'Gapejak', 'Jared', 'Meximutt', 'Soyak', 'Cryboyjak'];
    $name = random_int(1, 100) <= 60 ? 'Chud' : $names[random_int(0, count($names) - 1)];
    $post->name = $name;

    if ($name === 'brandon') $post->email = 'sage';

    $suffix = [
        'Alicia' => 'im trans btw',
        'Amerimutt' => 'or something',
        'Euromutt' => 'oder so',
        'Meximutt' => 'o algo',
        'Cryboyjak' => 'NOOOOOOOOOOOOOOOOOOOOOOOOOOO',
    ][$name] ?? '';

    if ($suffix !== '') {
        $post->body .= ($post->body === '' ? '' : ' ') . $suffix;
        $post->body_nomarkup .= ($post->body_nomarkup === '' ? '' : ' ') . $suffix;
    }
});
EOF

sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php
if ! grep -q "namerolls.php" inc/instance-config.php; then
    printf "\nrequire __DIR__ . '/namerolls.php';\n" >> inc/instance-config.php
fi

if ! grep -q "BEGIN name field" inc/instance-config.php; then
    cat >> inc/instance-config.php << 'EOF'

// BEGIN name field: only /pol/ has one
global $board;
$config['field_disable_name'] = ($board['uri'] ?? '') !== 'pol';
$config['mod']['bypass_field_disable'] = MOD; // keeps capcodes usable
// END name field
EOF
fi

php -l inc/namerolls.php
php -l inc/instance-config.php
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

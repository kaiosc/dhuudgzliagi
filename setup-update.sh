#!/bin/bash
# Run as root.
set -e
cd /var/www/vichan
cp inc/instance-config.php /root/instance-config.php.bak
sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php

# New filename so Cloudflare cannot serve the old cached top bar
cp js/boardbar.js js/boardbar-v2.js
grep -q "catalog.php" js/boardbar-v2.js || sed -i "/add('\/', 'Home', 'Home');/a\\            add('/catalog.php', 'Catalog', 'Catalog');" js/boardbar-v2.js

if ! grep -q "BEGIN update 2" inc/instance-config.php; then
    cat >> inc/instance-config.php << 'EOF'

// BEGIN update 2
foreach (['jpg', 'jpeg', 'png', 'gif', 'webp'] as $e) $config['allowed_ext'][] = $e;
$config['allowed_ext'] = array_values(array_unique($config['allowed_ext']));
foreach (['webm', 'mp4', 'mp3', 'ogg'] as $e) $config['allowed_ext_files'][] = $e;
$config['allowed_ext_files'] = array_values(array_unique($config['allowed_ext_files']));

// Random, unguessable names for new uploads
$config['filename_func'] = function ($file) { return bin2hex(random_bytes(16)); };

// Thread moving
$config['mod']['move'] = MOD;

// Capcodes: whole name coloured
$config['mod']['capcode'][MOD] = ['Mod'];
$config['mod']['capcode'][ADMIN] = ['Mod', 'Admin'];
$config['custom_capcode']['Mod'] = ['<span class="capcode" style="color:#ff1493">## %s</span>', 'color:#ff1493', 'color:#ff1493'];
$config['custom_capcode']['Admin'] = ['<span class="capcode" style="color:#d00000">## %s</span>', 'color:#d00000', 'color:#d00000'];

// Post arrow menu (hide) and top bar
$config['additional_javascript'] = array_values(array_diff($config['additional_javascript'], ['js/boardbar.js']));
foreach (['js/post-menu.js', 'js/post-filter.js', 'js/boardbar-v2.js'] as $s) $config['additional_javascript'][] = $s;
$config['additional_javascript'] = array_values(array_unique($config['additional_javascript']));
// END update 2
EOF
fi

php -l inc/instance-config.php
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

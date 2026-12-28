#!/bin/bash
# Run as root.
set -e
cd /var/www/vichan
cp inc/instance-config.php /root/instance-config.php.bak

for f in js/ajax.js js/file-selector.js js/show-backlinks.js js/auto-reload.js; do
    [ -f "$f" ] || { echo "Missing $f"; exit 1; }
done

sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php

if ! grep -q "BEGIN extra features" inc/instance-config.php; then
    cat >> inc/instance-config.php << 'EOF'

// BEGIN extra features
// Looser flood limits (seconds)
$config['flood_time'] = 3;
$config['flood_time_ip'] = 10;
$config['flood_time_same'] = 5;

// Video files
foreach (['webm', 'mp4'] as $e) $config['allowed_ext_files'][] = $e;
$config['allowed_ext_files'] = array_values(array_unique($config['allowed_ext_files']));

// Drag and drop, reply lists, live thread updates
$config['additional_javascript'] = array_values(array_diff($config['additional_javascript'], ['js/multi-image.js']));
foreach (['js/ajax.js', 'js/file-selector.js', 'js/show-backlinks.js', 'js/auto-reload.js', 'js/captcha-refresh.js'] as $s) $config['additional_javascript'][] = $s;
// END extra features
EOF
fi

# New captcha question after each AJAX post (harmless without the captcha)
cat > js/captcha-refresh.js << 'EOF'
$(document).ajaxComplete(function (e, xhr, settings) {
    if (String(settings.url).indexOf('post.php') !== -1) window.dispatchEvent(new Event('pageshow'));
});
EOF

cat > rules.html << 'EOF'
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Rules</title>
<link rel="stylesheet" href="/stylesheets/style.css">
</head>
<body>
<nav class="boardlist">[ <a href="/">Home</a> ]</nav>
<header><h1>Rules</h1></header>
<p style="text-align:center">No pornographic content.</p>
</body>
</html>
EOF

# Add a Rules link to the board bar
if [ -f js/boardbar.js ] && ! grep -q "rules.html" js/boardbar.js; then
    sed -i "/add('\/', 'Home', 'Home');/a\\            add('/rules.html', 'Rules', 'Rules');" js/boardbar.js
fi

# Stop accepting MOV, also if an earlier version of this script added it
sed -i "s/'mp4', 'mov'\]/'mp4']/" inc/instance-config.php

# Collect the media queue code for checking the link leak (no passwords)
{ cat inc/mediaqueue.php inc/mod/mediaqueue.php; sed -n '900,1320p' post.php; grep -n media_queue inc/instance-config.php; } > /root/mq-debug.txt

php -l inc/instance-config.php
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

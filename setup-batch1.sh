#!/bin/bash
# Run as root.
set -e
cd /var/www/vichan
command -v exiftool >/dev/null || apt-get install -y libimage-exiftool-perl
cp inc/instance-config.php /root/instance-config.php.bak
sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php

# Banners: download first, then move the old ones aside
new=$(mktemp -d)
base=https://raw.githubusercontent.com/kaiosc/dhuudgzliagi/main
curl -fsSL -o "$new/a.png" "$base/1796094992296b.png"
curl -fsSL -o "$new/b.jpg" "$base/1796247776176x.jpg"
curl -fsSL -o "$new/c.png" "$base/179715406%29476x.png"
mkdir -p static/banners "/root/old-banners-$$"
find static/banners -maxdepth 1 -type f -exec mv -t "/root/old-banners-$$" {} +
cp "$new"/* static/banners/
chmod 644 static/banners/*
chown -R www-data:www-data static/banners

cat > inc/strip-metadata.php << 'EOF'
<?php
// Cleans uploads before vichan processes them
if (!defined('METADATA_STRIPPED') && basename($_SERVER['SCRIPT_NAME'] ?? '') === 'post.php' && !empty($_FILES)) {
    define('METADATA_STRIPPED', true);
    foreach ($_FILES as $f) {
        $names = (array)$f['name'];
        $tmps = (array)$f['tmp_name'];
        foreach ($tmps as $i => $tmp) {
            if (!$tmp || !is_uploaded_file($tmp)) continue;
            $ext = strtolower(pathinfo($names[$i], PATHINFO_EXTENSION));
            $code = 0;
            if (in_array($ext, ['jpg', 'jpeg', 'png', 'gif', 'webp'])) {
                exec('exiftool -q -overwrite_original -all= -tagsfromfile @ -Orientation ' . escapeshellarg($tmp) . ' 2>&1', $o, $code);
            } elseif (in_array($ext, ['mp4', 'webm', 'mp3', 'ogg'])) {
                $out = "$tmp.clean.$ext";
                exec('ffmpeg -v error -y -i ' . escapeshellarg($tmp) . ' -map 0:v? -map 0:a? -map_metadata -1 -map_chapters -1 -c copy ' . escapeshellarg($out) . ' 2>&1', $o, $code);
                if ($code === 0) copy($out, $tmp);
                @unlink($out);
            }
            // Refuse the post rather than publish a file that still has metadata
            if ($code !== 0) die('Could not process that file. Try re-saving it.');
        }
    }
}
EOF

cat > js/batch1.js << 'EOF'
document.addEventListener('DOMContentLoaded', function () {
    var style = document.createElement('style');
    style.textContent = '.post.highlighted, .post:target { background: #f3a6a6 !important; }';
    document.head.appendChild(style);

    if (!document.body.classList.contains('active-thread')) return;
    var thread = document.querySelector('.thread');
    var bar = document.createElement('p');
    bar.innerHTML = '<button type="button">Update</button> <label><input type="checkbox" checked> Auto update (5s)</label> <span></span>';
    thread.after(bar);
    var button = bar.querySelector('button'), auto = bar.querySelector('input'), status = bar.querySelector('span');
    var busy = false;

    function update() {
        if (busy) return;
        busy = true;
        fetch(location.pathname, { cache: 'no-store' })
            .then(function (r) {
                if (!r.ok) throw new Error(r.status);
                return r.text();
            })
            .then(function (html) {
                var doc = new DOMParser().parseFromString(html, 'text/html');
                var added = 0;
                doc.querySelectorAll('.thread .post.reply').forEach(function (post) {
                    if (document.getElementById(post.id)) return;
                    var node = document.importNode(post, true);
                    thread.insertBefore(node, thread.querySelector(':scope > br.clear'));
                    node.after(document.createElement('br'));
                    if (window.jQuery) jQuery(document).trigger('new_post', node);
                    added++;
                });
                status.textContent = added ? added + ' new' : '';
            })
            .catch(function () { status.textContent = 'Update failed'; })
            .finally(function () { busy = false; });
    }
    button.onclick = update;
    setInterval(function () { if (auto.checked && !document.hidden) update(); }, 5000);
});
EOF

if ! grep -q "BEGIN batch 1" inc/instance-config.php; then
    cat >> inc/instance-config.php << 'EOF'

// BEGIN batch 1
require __DIR__ . '/strip-metadata.php';
$config['reply_limit'] = 500; // threads stop bumping
global $board;
if (($board['uri'] ?? '') === 'b') $config['max_pages'] = 40;
$config['additional_javascript'] = array_values(array_diff($config['additional_javascript'], ['js/auto-reload.js']));
$config['additional_javascript'][] = 'js/batch1.js';
// END batch 1
EOF
fi

php -l inc/strip-metadata.php
php -l inc/instance-config.php
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

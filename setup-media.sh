#!/bin/bash
# Run as root. Inline video/audio player and smaller expanded images.
set -e
cd /var/www/vichan
cp inc/instance-config.php /root/instance-config.php.bak
sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php

cat > js/media-fix.js << 'EOF'
(function () {
    var style = document.createElement('style');
    style.textContent = 'img.full-image, video.inline-player { max-width: min(100%, 800px) !important; max-height: 80vh !important; width: auto !important; height: auto !important; }';
    document.head.appendChild(style);

    // Capture phase, so this runs before vichan's own click handlers
    document.addEventListener('click', function (e) {
        if (e.button !== 0 || e.ctrlKey || e.metaKey || e.shiftKey) return;
        var img = e.target.closest('img.post-image');
        var link = img && img.closest('a');
        if (!link) return;
        var url = new URL(link.href);
        var src = url.searchParams.get('v') || url.pathname;
        var match = src.match(/\.(webm|mp4|mp3|ogg)$/i);
        if (!match) return;
        e.preventDefault();
        e.stopImmediatePropagation();

        var player = document.createElement(match[1].toLowerCase() === 'mp3' ? 'audio' : 'video');
        player.className = 'inline-player';
        player.controls = true;
        player.autoplay = true;
        player.src = src;
        var close = document.createElement('a');
        close.href = '#';
        close.textContent = '[Close]';
        var box = document.createElement('div');
        box.append(close, document.createElement('br'), player);
        close.onclick = function (ev) {
            ev.preventDefault();
            player.pause();
            box.remove();
            link.style.display = '';
        };
        link.style.display = 'none';
        link.after(box);
    }, true);
})();
EOF

if ! grep -q "js/media-fix.js" inc/instance-config.php; then
    cat >> inc/instance-config.php << 'EOF'

$config['additional_javascript'] = array_values(array_diff($config['additional_javascript'], ['js/expand-video.js']));
$config['additional_javascript'][] = 'js/media-fix.js';
EOF
fi

php -l inc/instance-config.php
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

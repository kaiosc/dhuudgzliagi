#!/bin/bash
# Run as root, after setup-batch1.sh and setup-restrict.sh
set -e
cd /var/www/vichan
[ -f inc/strip-metadata.php ] || { echo "Run setup-batch1.sh first"; exit 1; }
[ -f inc/board-access.php ] || { echo "Run setup-restrict.sh first"; exit 1; }
cp inc/instance-config.php /root/instance-config.php.bak
mkdir -p /root/batch3-backup
cp inc/strip-metadata.php templates/post_thread.html templates/post_reply.html templates/mod/media_queue.html stylesheets/style.css /root/batch3-backup/
rm -f hashban.php

# 1. Strip metadata from every upload; refuse types that cannot be cleaned
cat > inc/strip-metadata.php << 'EOF'
<?php
if (!defined('METADATA_STRIPPED') && basename($_SERVER['SCRIPT_NAME'] ?? '') === 'post.php' && !empty($_FILES)) {
    define('METADATA_STRIPPED', true);
    $types = [IMAGETYPE_JPEG => 'jpg', IMAGETYPE_PNG => 'png', IMAGETYPE_GIF => 'gif', IMAGETYPE_WEBP => 'webp'];
    foreach ($_FILES as $f) {
        $names = (array)$f['name'];
        foreach ((array)$f['tmp_name'] as $i => $tmp) {
            if (!$tmp || !is_uploaded_file($tmp)) continue;
            $ext = strtolower(pathinfo($names[$i], PATHINFO_EXTENSION));
            $code = 0;
            $out = "$tmp.clean";
            if (in_array($ext, ['jpg', 'jpeg', 'png', 'gif', 'webp'])) {
                // Trust the file's real type, not its name
                $info = @getimagesize($tmp);
                if (!$info || !isset($types[$info[2]])) die('That is not a valid image.');
                $t = $types[$info[2]];
                $anim = ($t === 'gif' || $t === 'webp') ? '-coalesce' : '-auto-orient';
                exec('convert ' . escapeshellarg("$t:$tmp") . " $anim -strip -define png:exclude-chunks=date,time " . escapeshellarg("$t:$out") . ' 2>&1', $o, $code);
            } elseif (in_array($ext, ['mp4', 'webm', 'mp3', 'ogg'])) {
                $out .= ".$ext";
                exec('ffmpeg -v error -y -i ' . escapeshellarg($tmp) . ' -map 0:V? -map 0:a? -map_metadata -1 -map_chapters -1 -fflags +bitexact -c copy ' . escapeshellarg($out) . ' 2>&1', $o, $code);
            } else {
                die('That file type is not allowed.');
            }
            if ($code !== 0 || !copy($out, $tmp)) die('Could not process that file. Try re-saving it.');
            @unlink($out);
        }
    }
}
EOF

# 2. Per-thread IDs checkbox, and a personal "Hide this image" filter
cat > js/userfilter.js << 'EOF'
document.addEventListener('DOMContentLoaded', function () {
    var form = document.querySelector('form[name="post"]');
    if (form && !form.elements.thread) {
        var row = form.querySelector('table').insertRow(-1);
        row.innerHTML = '<th>IDs</th><td><label><input type="checkbox" name="thread_ids" value="1"> Show poster IDs in this thread</label></td>';
    }

    // Saved in this browser only; nobody else is affected
    function load() {
        try { return JSON.parse(localStorage.getItem('hiddenImages')) || []; } catch (e) { return []; }
    }
    function save(list) {
        try { localStorage.setItem('hiddenImages', JSON.stringify(list)); } catch (e) {}
    }
    async function hashImage(img) {
        await img.decode();
        var c = document.createElement('canvas');
        c.width = img.naturalWidth;
        c.height = img.naturalHeight;
        var x = c.getContext('2d');
        x.drawImage(img, 0, 0);
        var digest = await crypto.subtle.digest('SHA-256', x.getImageData(0, 0, c.width, c.height).data);
        return Array.from(new Uint8Array(digest), function (b) { return b.toString(16).padStart(2, '0'); }).join('');
    }
    function minimize(img, hash) {
        var file = img.closest('.file') || img.parentElement;
        var opFiles = img.closest('.thread > .files');
        var target = opFiles ? opFiles.parentElement : file;
        if (target.dataset.hidden) return;
        target.dataset.hidden = '1';
        var parts = Array.from(target.children);
        parts.forEach(function (el) { el.dataset.display = el.style.display; el.style.display = 'none'; });
        var note = document.createElement('a');
        note.href = '#';
        note.textContent = opFiles ? '[Hidden thread: show and unfilter]' : '[Hidden image: show and unfilter]';
        note.onclick = function (e) {
            e.preventDefault();
            save(load().filter(function (h) { return h !== hash; }));
            parts.forEach(function (el) { el.style.display = el.dataset.display; });
            delete target.dataset.hidden;
            note.remove();
        };
        target.appendChild(note);
    }
    function scan() {
        var list = load();
        if (!list.length) return;
        document.querySelectorAll('img.post-image').forEach(function (img) {
            hashImage(img).then(function (h) { if (list.indexOf(h) !== -1) minimize(img, h); }).catch(function () {});
        });
    }
    scan();
    if (window.jQuery) jQuery(document).on('new_post', scan);

    document.addEventListener('click', function (e) {
        var btn = e.target.closest('.post-btn');
        if (!btn) return;
        var post = btn.closest('.post');
        if (!post) return;
        var img = post.classList.contains('op')
            ? post.parentElement.querySelector(':scope > .files img.post-image')
            : post.querySelector('img.post-image');
        if (!img) return;
        setTimeout(function () {
            var menu = document.querySelector('.post-menu ul');
            if (!menu) return;
            var li = document.createElement('li');
            li.textContent = 'Hide this image';
            li.onclick = function () {
                hashImage(img).then(function (h) {
                    var list = load();
                    if (list.indexOf(h) === -1) list.push(h);
                    save(list);
                    minimize(img, h);
                });
            };
            menu.appendChild(li);
        }, 0);
    }, true);
});
EOF

cat > inc/thread-ids.php << 'EOF'
<?php
event_handler('post', function ($post) {
    global $board;
    if (!empty($post->op)) {
        $on = !empty($_POST['thread_ids']);
    } else {
        $q = query(sprintf('SELECT `body_nomarkup` FROM ``posts_%s`` WHERE `id` = %d', $board['uri'], (int)$post->thread)) or error(db_error());
        $on = strpos((string)$q->fetchColumn(), '<tinyboard ids>') !== false;
    }
    if ($on) $post->body_nomarkup .= "\n<tinyboard ids>1</tinyboard>";
});
EOF
for t in templates/post_thread.html templates/post_reply.html; do
    grep -q "post.modifiers.ids" "$t" || sed -i 's/config\.poster_ids/(config.poster_ids or post.modifiers.ids)/g' "$t"
    grep -q "post.modifiers.ids" "$t" || echo "WARNING: per-thread IDs not added to $t"
done

# 4. Media queue: refresh every 5s, and an image inspector for staff
sed -i '/<script id="mq-refresh">/,/<\/script>/d' templates/mod/media_queue.html
cat >> templates/mod/media_queue.html << 'EOF'
<script id="mq-refresh">
(function () {
    var sel = 'img[src*="media-queue/file"]';

    function inspect(src) {
        var box = document.createElement('div');
        box.id = 'mq-inspect';
        box.style.cssText = 'position:fixed;inset:0;z-index:999;background:#222;color:#fff;overflow:auto;padding:10px;text-align:center';
        box.innerHTML = '<p>Brightness <input type="range" data-k="b" min="-255" max="255" value="0"> ' +
            'Contrast <input type="range" data-k="c" min="0.2" max="12" step="0.1" value="1"> ' +
            'Gamma <input type="range" data-k="g" min="0.1" max="5" step="0.1" value="1"> ' +
            'View <select data-k="v"><option value="all">Normal</option><option value="0">Red only</option><option value="1">Green only</option>' +
            '<option value="2">Blue only</option><option value="a">Transparency</option><option value="lsb">Lowest bits</option></select> ' +
            '<label><input type="checkbox" data-k="i"> Invert</label> <button type="button">Close</button></p><canvas style="max-width:100%"></canvas>';
        document.body.appendChild(box);
        box.querySelector('button').onclick = function () { box.remove(); };
        var canvas = box.querySelector('canvas'), ctx = canvas.getContext('2d'), original;
        function val(k) { return box.querySelector('[data-k="' + k + '"]'); }
        function draw() {
            if (!original) return;
            var out = ctx.createImageData(canvas.width, canvas.height), d = original.data, o = out.data;
            var b = +val('b').value, c = +val('c').value, g = +val('g').value, v = val('v').value, inv = val('i').checked;
            for (var p = 0; p < d.length; p += 4) {
                for (var k = 0; k < 3; k++) {
                    var n = v === 'all' ? d[p + k] : v === 'a' ? d[p + 3] : v === 'lsb' ? (d[p + k] & 1) * 255 : d[p + +v];
                    n = 255 * Math.pow(n / 255, g);
                    n = (n - 128) * c + 128 + b;
                    o[p + k] = inv ? 255 - n : n;
                }
                o[p + 3] = 255;
            }
            ctx.putImageData(out, 0, 0);
        }
        var img = new Image();
        img.onload = function () {
            canvas.width = img.naturalWidth;
            canvas.height = img.naturalHeight;
            ctx.drawImage(img, 0, 0);
            original = ctx.getImageData(0, 0, canvas.width, canvas.height);
            draw();
        };
        img.src = src;
        box.oninput = draw;
    }

    function addButtons() {
        document.querySelectorAll(sel).forEach(function (img) {
            var a = document.createElement('button');
            a.type = 'button';
            a.textContent = 'Inspect';
            a.onclick = function () { inspect(img.getAttribute('src').replace(/\/thumb$/, '/full')); };
            (img.closest('a') || img).after(a);
        });
    }
    function list(d) {
        return Array.from(d.querySelectorAll('[src*="media-queue/file"]')).map(function (e) { return e.getAttribute('src'); }).join();
    }
    document.addEventListener('DOMContentLoaded', addButtons);
    setInterval(function () {
        var busy = document.hidden || document.getElementById('mq-inspect') || document.querySelector('input:checked') ||
            Array.from(document.querySelectorAll('video')).some(function (v) { return !v.paused; }) ||
            /^(INPUT|SELECT|TEXTAREA)$/.test(document.activeElement.tagName);
        if (busy) return;
        fetch('?/media-queue', { cache: 'no-store' }).then(function (r) { return r.text(); }).then(function (html) {
            var doc = new DOMParser().parseFromString(html, 'text/html');
            if (doc.querySelector('[name="login"]') || list(doc) === list(document)) return;
            document.body.replaceChildren.apply(document.body, Array.from(doc.body.childNodes));
            addButtons();
        });
    }, 5000);
})();
</script>
EOF

# 5. Cleaner look and site name
if ! grep -q "soyteen theme" stylesheets/style.css; then
    cat >> stylesheets/style.css << 'EOF'

/* soyteen theme */
body { font-family: system-ui, Arial, sans-serif; background: #eef0ff; color: #111; margin: 0 10px; }
.boardlist { background: #9988ee; padding: 7px 10px; margin: 0 -10px 10px; color: #111; }
.boardlist a { color: #111; font-weight: bold; text-decoration: none; }
header h1 { font-family: inherit; color: #3b2f80; letter-spacing: 0; }
.post.reply { background: #dcdfff; border: 1px solid #b7bbe8; border-radius: 4px; }
input, textarea, button, select { font: inherit; border: 1px solid #99a; border-radius: 3px; padding: 3px 6px; }
.board_image { display: block; margin: 8px auto; border-radius: 4px; }
footer { font-size: 10px; opacity: .5; }
EOF
fi

sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php
sed -i 's#js/batch3\.js#js/userfilter.js#' inc/instance-config.php
if ! grep -q "BEGIN batch 3" inc/instance-config.php; then
    cat >> inc/instance-config.php << 'EOF'

// BEGIN batch 3
require __DIR__ . '/thread-ids.php';
$config['additional_javascript'][] = 'js/userfilter.js';
$config['site_name'] = 'soyteen.party';
// END batch 3
EOF
fi

for f in inc/strip-metadata.php inc/thread-ids.php inc/instance-config.php; do
    php -l "$f"
done
systemctl restart php8.4-fpm
echo "Done. Purge the Cloudflare cache and use Rebuild in the mod dashboard."

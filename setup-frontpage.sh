#!/bin/bash
# Run as root, after the topbar script.
set -e
cd /var/www/vichan
[ -f inc/visible-boards.php ] || { echo "Run setup-topbar.sh first"; exit 1; }
cp inc/instance-config.php /root/instance-config.php.bak
[ -f index.php ] && cp index.php /root/index.php.bak

cat > index.php << 'EOF'
<?php
require_once 'inc/bootstrap.php';
$h = fn($s) => htmlspecialchars((string)$s, ENT_QUOTES, 'UTF-8');
$boards = require 'inc/visible-boards.php';
foreach ($boards as &$b) {
    $q = query(sprintf('SELECT COALESCE(SUM(`time` > %d), 0) AS pph,
        COUNT(DISTINCT CASE WHEN `time` > %d THEN `ip` END) AS posters,
        COALESCE(MAX(`id`), 0) AS posts FROM ``posts_%s``',
        time() - 3600, time() - 259200, $b['uri'])) or error(db_error());
    $b += $q->fetch(PDO::FETCH_ASSOC);
}
unset($b);
usort($boards, fn($x, $y) => $y['pph'] <=> $x['pph']);
?>
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>soyteen.party</title>
<link rel="stylesheet" href="/stylesheets/style.css">
<script src="/js/boardbar-v4.js"></script>
<style>
  .wrap { overflow-x: auto; margin: 24px 8px; }
  table.boards { margin: auto; max-width: 560px; border-collapse: collapse; border: 1px solid #000; background: #fff; color: #000; }
  .boards th { background: #98e; text-align: left; }
  .boards th, .boards td { padding: 3px 6px; }
  .boards td { border-top: 1px solid #bbc; }
</style>
</head>
<body>
<header><h1>soyteen.party</h1></header>
<div class="wrap">
<table class="boards">
  <tr><th>Board</th><th>Subtitle</th><th>PPH</th><th>Posters</th><th>Posts</th></tr>
<?php foreach ($boards as $b): ?>
  <tr>
    <td><a href="/<?= $h($b['uri']) ?>/index.html">/<?= $h($b['uri']) ?>/ - <?= $h($b['title']) ?></a></td>
    <td><?= $h($b['subtitle'] ?? '') ?></td>
    <td><?= (int)$b['pph'] ?></td>
    <td><?= (int)$b['posters'] ?></td>
    <td><?= (int)$b['posts'] ?></td>
  </tr>
<?php endforeach; ?>
</table>
</div>
</body>
</html>
EOF

cat > boardbar.php << 'EOF'
<?php
require_once 'inc/bootstrap.php';
$list = [];
foreach (require 'inc/visible-boards.php' as $b) {
    $list[] = ['uri' => $b['uri'], 'title' => $b['title']];
}
header('Content-Type: application/json');
header('Cache-Control: no-store');
echo json_encode($list);
EOF

cat > js/boardbar-v4.js << 'EOF'
document.addEventListener('DOMContentLoaded', function () {
    fetch('/boardbar.php', { cache: 'no-store' })
        .then(function (r) { return r.json(); })
        .then(function (boards) {
            document.querySelectorAll('.boardlist').forEach(function (el) { el.remove(); });
            var bar = document.createElement('nav');
            bar.className = 'boardlist';
            function add(href, text, title) {
                var a = document.createElement('a');
                a.href = href;
                a.textContent = text;
                a.title = title;
                bar.append('[ ', a, ' ] ');
            }
            add('/', 'Home', 'Home');
            add('/catalog.php', 'Catalog', 'Catalog');
            add('/rules.html', 'Rules', 'Rules');
            boards.forEach(function (b) {
                add('/' + encodeURIComponent(b.uri) + '/index.html', b.uri, b.title);
            });
            document.body.prepend(bar);
            // The login page has a "login" button; the dashboard does not
            fetch('/mod.php?/', { cache: 'no-store', credentials: 'same-origin' })
                .then(function (r) { return r.ok ? r.text() : ''; })
                .then(function (html) {
                    if (!html || html.indexOf('name="login"') !== -1) return;
                    var a = document.createElement('a');
                    a.href = '/mod.php?/';
                    a.textContent = 'Dash';
                    bar.prepend('[ ', a, ' ] ');
                });
        });
});
EOF

sed -i "s#js/boardbar-v2\.js#js/boardbar-v4.js#g; s#js/boardbar\.js#js/boardbar-v4.js#g; s#js/boardbar-v3\.js#js/boardbar-v4.js#g" inc/instance-config.php

for f in index.php boardbar.php inc/instance-config.php; do
    php -l "$f"
done
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

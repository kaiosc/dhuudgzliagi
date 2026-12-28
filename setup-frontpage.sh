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
    $q = query(sprintf('SELECT COUNT(*) FROM ``posts_%s`` WHERE `time` > %d', $b['uri'], time() - 3600)) or error(db_error());
    $b['pph'] = (int)$q->fetchColumn();
}
unset($b);
?>
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>soyteen.party</title>
<link rel="stylesheet" href="/stylesheets/style.css">
<script src="/js/boardbar-v3.js"></script>
<style>
  .boards { display: flex; flex-wrap: wrap; justify-content: center; gap: 12px; margin: 30px 8px; }
  .boards a { display: block; min-width: 130px; padding: 14px; border: 1px solid; text-align: center; }
</style>
</head>
<body>
<header><h1>soyteen.party</h1></header>
<div class="boards">
<?php foreach ($boards as $b): ?>
  <a href="/<?= $h($b['uri']) ?>/index.html"><b>/<?= $h($b['uri']) ?>/</b><br><?= $h($b['title']) ?><br><?= $b['pph'] ?> PPH</a>
<?php endforeach; ?>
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
// Only decides whether to show the link; mod.php still checks the login
if (isset($_COOKIE[$config['cookies']['mod']])) header('X-Mod: 1');
echo json_encode($list);
EOF

cat > js/boardbar-v3.js << 'EOF'
document.addEventListener('DOMContentLoaded', function () {
    var isMod = false;
    fetch('/boardbar.php', { cache: 'no-store' })
        .then(function (r) { isMod = r.headers.get('X-Mod') === '1'; return r.json(); })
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
            if (isMod) add('/mod.php?/', 'Dash', 'Mod dashboard');
            add('/', 'Home', 'Home');
            add('/catalog.php', 'Catalog', 'Catalog');
            add('/rules.html', 'Rules', 'Rules');
            boards.forEach(function (b) {
                add('/' + encodeURIComponent(b.uri) + '/index.html', b.uri, b.title);
            });
            document.body.prepend(bar);
        });
});
EOF

sed -i "s#js/boardbar-v2\.js#js/boardbar-v3.js#g; s#js/boardbar\.js#js/boardbar-v3.js#g" inc/instance-config.php

for f in index.php boardbar.php inc/instance-config.php; do
    php -l "$f"
done
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

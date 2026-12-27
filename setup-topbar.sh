#!/bin/bash
set -e
cd /var/www/vichan
cp inc/instance-config.php /root/instance-config.php.bak

mkdir -p /var/www/vichan_data
touch /var/www/vichan_data/secret_boards.txt
chown -R www-data:www-data /var/www/vichan_data

cat > inc/visible-boards.php << 'EOF'
<?php
$secret = @file('/var/www/vichan_data/secret_boards.txt', FILE_IGNORE_NEW_LINES) ?: [];
$secret = array_map(fn($s) => trim($s, " \t\r/"), $secret);
return array_values(array_filter(listBoards(), fn($b) => !in_array($b['uri'], $secret, true)));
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

cat > js/boardbar.js << 'EOF'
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
            boards.forEach(function (b) {
                add('/' + encodeURIComponent(b.uri) + '/index.html', b.uri, b.title);
            });
            document.body.prepend(bar);
        });
});
EOF

sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php
# Remove the old hand-written board list
sed -i "/\$config\['boards'\]/d" inc/instance-config.php
if ! grep -q "js/boardbar.js" inc/instance-config.php; then
    printf "\n\$config['additional_javascript'][] = 'js/boardbar.js';\n" >> inc/instance-config.php
fi

# Hide secret boards on the homepage too
if [ -f index.php ]; then
    sed -i "s#\$boards = listBoards();#\$boards = require 'inc/visible-boards.php';#" index.php
fi

for f in inc/visible-boards.php boardbar.php inc/instance-config.php; do
    php -l "$f"
done
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

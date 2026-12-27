#!/bin/bash

set -e
cd /var/www/vichan
cp inc/instance-config.php /root/instance-config.php.bak


mkdir -p /var/www/vichan_data/captcha
[ -s /var/www/vichan_data/captcha.key ] || head -c 32 /dev/urandom | base64 > /var/www/vichan_data/captcha.key
chown -R www-data:www-data /var/www/vichan_data

cat > captcha.php << 'EOF'
<?php
$key = file_get_contents('/var/www/vichan_data/captcha.key');
$a = random_int(2, 20);
$b = random_int(2, 20);
$exp = time() + 3600;
$nonce = bin2hex(random_bytes(12));
$sig = hash_hmac('sha256', "$nonce|$exp|" . ($a + $b), $key);
header('Content-Type: application/json');
header('Cache-Control: no-store');
echo json_encode(['q' => "$a + $b = ?", 'token' => "$nonce|$exp|$sig"]);
EOF

cat > inc/captcha-check.php << 'EOF'
<?php
if (!defined('CAPTCHA_CHECKED')
    && basename($_SERVER['SCRIPT_NAME'] ?? '') === 'post.php'
    && isset($_POST['board'])
    && !isset($_POST['delete'])
    && !isset($_POST['report'])) {
    define('CAPTCHA_CHECKED', true);
    $dir = '/var/www/vichan_data/captcha';
    $key = file_get_contents('/var/www/vichan_data/captcha.key');
    $p = explode('|', (string)($_POST['captcha_token'] ?? ''));
    $answer = trim((string)($_POST['captcha_answer'] ?? ''));
    $ok = count($p) === 3
        && ctype_xdigit($p[0])
        && (int)$p[1] >= time()
        && hash_equals(hash_hmac('sha256', "$p[0]|$p[1]|$answer", $key), $p[2]);
    // "x" mode fails if this question was already used
    if (!$ok || !($used = @fopen("$dir/$p[0]", 'x'))) {
        http_response_code(403);
        die('Wrong or expired captcha. Go back and try again.');
    }
    fclose($used);
    foreach (glob("$dir/*") as $old) {
        if (filemtime($old) < time() - 7200) @unlink($old);
    }
}
EOF

cat > js/math-captcha.js << 'EOF'
window.addEventListener('pageshow', function () {
    var form = document.querySelector('form[name="post"]');
    if (!form) return;
    var row = document.getElementById('captcha-row');
    if (!row) {
        row = form.querySelector('table').insertRow(-1);
        row.id = 'captcha-row';
        row.innerHTML = '<th></th><td><input type="text" name="captcha_answer" size="6" required autocomplete="off"><input type="hidden" name="captcha_token"></td>';
    }
    fetch('/captcha.php', { cache: 'no-store' })
        .then(function (r) { return r.json(); })
        .then(function (c) {
            row.cells[0].textContent = c.q;
            form.elements.captcha_token.value = c.token;
            form.elements.captcha_answer.value = '';
        });
});
EOF

if ! grep -q "captcha-check.php" inc/instance-config.php; then
    sed -i '/^[[:space:]]*?>[[:space:]]*$/d' inc/instance-config.php
    cat >> inc/instance-config.php << 'EOF'

require __DIR__ . '/captcha-check.php';
$config['additional_javascript'][] = 'js/math-captcha.js';
EOF
fi

for f in captcha.php inc/captcha-check.php inc/instance-config.php; do
    php -l "$f"
done
systemctl restart php8.4-fpm
echo "Done. Now use Rebuild in the mod dashboard."

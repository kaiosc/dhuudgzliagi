<?php
require_once 'inc/bootstrap.php';

$boards = listBoards();
$h = fn($s) => htmlspecialchars((string)$s, ENT_QUOTES, 'UTF-8');
?>
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>soyteen.party</title>
<link rel="stylesheet" href="/stylesheets/style.css">
<style>
  .boardlist { padding: 4px 0; }
  main { max-width: 600px; margin: 40px auto; padding: 0 12px; text-align: center; }
  ul { list-style: none; padding: 0; font-size: 1.2em; line-height: 2; }
</style>
</head>
<body>
<nav class="boardlist">
  [ <a href="/">Home</a> ]
<?php foreach ($boards as $b): ?>
  [ <a href="/<?= $h($b['uri']) ?>/index.html"><?= $h($b['uri']) ?></a> ]
<?php endforeach; ?>
</nav>
<main>
  <header><h1>soyteen.party</h1></header>
  <p>Pick a board to start posting.</p>
  <ul>
<?php foreach ($boards as $b): ?>
    <li><a href="/<?= $h($b['uri']) ?>/index.html">/<?= $h($b['uri']) ?>/ - <?= $h($b['title']) ?></a></li>
<?php endforeach; ?>
  </ul>
</main>
</body>
</html>

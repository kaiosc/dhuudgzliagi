<?php
require_once 'inc/bootstrap.php';

$h = fn($s) => htmlspecialchars((string)$s, ENT_QUOTES, 'UTF-8');
$all = listBoards();
$listed = is_file('inc/visible-boards.php') ? require 'inc/visible-boards.php' : $all;
$only = (string)($_GET['board'] ?? '');
$boards = $only === '' ? $listed : array_filter($all, fn($b) => $b['uri'] === $only);

$threads = [];
foreach ($boards as $b) {
  $q = query(sprintf('SELECT `id`, `subject`, `body_nomarkup`, `files`, `bump` FROM ``posts_%s`` WHERE `thread` IS NULL ORDER BY `bump` DESC LIMIT 150', $b['uri'])) or error(db_error());
    foreach ($q->fetchAll(PDO::FETCH_ASSOC) as $t) {
        $t['board'] = $b['uri'];
        $threads[] = $t;
    }
}
usort($threads, fn($x, $y) => $y['bump'] <=> $x['bump']);
?>
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Catalog</title>
<link rel="stylesheet" href="/stylesheets/style.css">
<style>
  .grid { display: flex; flex-wrap: wrap; justify-content: center; gap: 12px; }
  .item { width: 180px; text-align: center; overflow-wrap: anywhere; }
  .item img { max-width: 160px; max-height: 160px; }
</style>
</head>
<body>
<nav class="boardlist">
  [ <a href="/">Home</a> ] [ <a href="/catalog.php">All boards</a> ]
<?php foreach ($listed as $b): ?>
  [ <a href="/catalog.php?board=<?= $h(urlencode($b['uri'])) ?>"><?= $h($b['uri']) ?></a> ]
<?php endforeach; ?>
</nav>
<header><h1><?= $only === '' ? 'Catalog' : '/' . $h($only) . '/ catalog' ?></h1></header>
<div class="grid">
<?php foreach ($threads as $t):
    $files = json_decode((string)$t['files'], true);
    $thumb = $files[0]['thumb'] ?? '';
    $hasThumb = !in_array($thumb, ['', 'file', 'spoiler', 'deleted'], true);
?>
  <div class="item">
    <a href="/<?= $h($t['board']) ?>/res/<?= (int)$t['id'] ?>.html">
<?php if ($hasThumb): ?>
      <img src="/<?= $h($t['board']) ?>/thumb/<?= $h($thumb) ?>" alt="">
<?php else: ?>
      [Open thread]
<?php endif; ?>
    </a>
    <p>/<?= $h($t['board']) ?>/ <b><?= $h($t['subject']) ?></b><br><?= $h(mb_substr((string)$t['body_nomarkup'], 0, 100)) ?></p>
  </div>
<?php endforeach; ?>
</div>
</body>
</html>

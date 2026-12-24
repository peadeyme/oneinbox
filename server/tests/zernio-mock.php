<?php
// A stand-in for Zernio: every profile's data under one key, like the real one.
$S = getenv('MOCK_STATE');
$st = is_file($S) ? json_decode((string)file_get_contents($S), true) : ['calls' => [], 'accounts' => [], 'autos' => [], 'convs' => [], 'posts' => []];
$m = $_SERVER['REQUEST_METHOD'];
$p = parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH);
$b = json_decode((string)file_get_contents('php://input'), true) ?: [];
if ($p === '/_state') { if ($m === 'POST') file_put_contents($S, json_encode($b)); else echo json_encode($st); exit; }
$st['calls'][] = [$m, $p, $_GET, $b];
file_put_contents($S, json_encode($st), LOCK_EX);
header('Content-Type: application/json');
$go = function ($d, $c = 200) { http_response_code($c); echo json_encode($d); exit; };
if ($p === '/accounts') $go(['accounts' => array_values(array_filter($st['accounts'], fn($a) => ($a['profileId'] ?? '') === ($_GET['profileId'] ?? '')))]);
if ($p === '/profiles') $go(['profile' => ['_id' => 'prof-' . ($b['externalId'] ?? 'x')]]);
if (str_starts_with($p, '/connect/')) $go(['authUrl' => 'https://example.com/login']);
if ($p === '/comment-automations' && $m === 'GET') $go(['automations' => array_values(array_filter($st['autos'], fn($a) => $a['profileId'] === ($_GET['profileId'] ?? '')))]);
// 24-12: what the page has out now, and the comments under a post
if ($p === '/posts/sync-external') $go(['posts' => $st['external'] ?? []]);
if (preg_match('#^/inbox/comments/([^/]+)$#', $p, $x) && $m === 'GET') $go(['comments' => $st['comments'][$x[1]] ?? []]);
if ($p === '/comment-automations') $go(['automation' => ['id' => 'auto-new-1'] + $b]);
if ($p === '/inbox/conversations') $go(['data' => array_values(array_filter($st['convs'], fn($c) => $c['accountId'] === ($_GET['accountId'] ?? '')))]);
if (preg_match('#^/posts/(.+)$#', $p, $x) && $m === 'GET') $go(isset($st['posts'][$x[1]]) ? ['post' => $st['posts'][$x[1]]] : ['error' => 'no'], isset($st['posts'][$x[1]]) ? 200 : 404);
if (str_ends_with($p, '/messages') && $m === 'GET') $go(['messages' => [['id' => 'm1', 'message' => 'سلام', 'direction' => 'incoming', 'sentAt' => date('c')]]]);
$go(['success' => true, 'data' => ['messageId' => 'x1'], 'post' => ['status' => 'published', '_id' => 'p1'], 'ok' => true]);

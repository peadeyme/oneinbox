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
// the shops' own gateways: a merchant with «good» in it works; «paid» holds the ids somebody paid for (id => rial)
if ($p === '/v1/request') { http_response_code(200); echo json_encode(str_contains((string)$b['merchant'], 'good') ? ['result' => 100, 'trackId' => 700000 + count($st['calls'])] : ['result' => 102]); exit; }
if ($p === '/v1/verify') {
    if (!empty($st['down'])) { http_response_code(503); exit; }
    $a = $st['paid'][(string)$b['trackId']] ?? null;
    echo json_encode($a === null ? ['result' => 202] : ['result' => 100, 'amount' => $a, 'refNumber' => 'REF' . $b['trackId']]);
    exit;
}
$go = function ($d, $c = 200) { http_response_code($c); echo json_encode($d); exit; };
if ($p === '/accounts') $go(['accounts' => array_values(array_filter($st['accounts'], fn($a) => ($a['profileId'] ?? '') === ($_GET['profileId'] ?? '')))]);
if ($p === '/profiles') $go(['profile' => ['_id' => 'prof-' . ($b['externalId'] ?? 'x')]]);
if (str_starts_with($p, '/connect/')) $go(['authUrl' => 'https://example.com/login']);
if ($p === '/comment-automations' && $m === 'GET') $go(['automations' => array_values(array_filter($st['autos'], fn($a) => $a['profileId'] === ($_GET['profileId'] ?? '')))]);
// 27-12: a rule turned off / on stays so (failPatch: Zernio is down for changes)
if (preg_match('#^/comment-automations/([^/]+)$#', $p, $x) && $m === 'PATCH') {
    if (!empty($st['failPatch'])) $go(['error' => 'down'], 500);
    if (!empty($st['noClear']) && (($b['commentReply'] ?? null) === '' || (array_key_exists('dmMedia', $b) && $b['dmMedia'] === null))) $go(['error' => 'commentReply must not be empty'], 400);
    foreach ($st['autos'] as &$a) if ($a['id'] === $x[1]) $a = array_merge($a, $b);
    unset($a);
    file_put_contents($S, json_encode($st), LOCK_EX);
    $was = array_values(array_filter($st['autos'], fn($a) => $a['id'] === $x[1]))[0] ?? [];
    $go(['automation' => ['id' => $x[1]] + $b + $was]);
}
if (preg_match('#^/comment-automations/([^/]+)/logs$#', $p, $x)) $go(['logs' => array_slice($st['logs'][$x[1]] ?? [], (int)($_GET['skip'] ?? 0), (int)($_GET['limit'] ?? 50)), 'pagination' => ['hasMore' => count($st['logs'][$x[1]] ?? []) > (int)($_GET['skip'] ?? 0) + (int)($_GET['limit'] ?? 50)]]);
if ($p === '/analytics/instagram/account-insights') $go(!empty($st['noMetrics']) && isset($_GET['metrics']) ? ['error' => 'x'] : ['metrics' => ['reach' => ['total' => 5], 'profile_views' => ['total' => 7]], 'dateRange' => ['since' => $_GET['fromDate'], 'until' => $_GET['toDate']]], !empty($st['noMetrics']) && isset($_GET['metrics']) ? 400 : 200);
// 24-12: what the page has out now, and the comments under a post
if ($p === '/posts/sync-external') $go(['posts' => $st['external'] ?? []]);
if (preg_match('#^/inbox/comments/([^/]+)$#', $p, $x) && $m === 'GET') $go(['comments' => $st['comments'][$x[1]] ?? []]);
if ($p === '/comment-automations') $go(['automation' => ['id' => 'auto-new-1'] + $b]);
if ($p === '/inbox/conversations') $go(['data' => array_values(array_filter($st['convs'], fn($c) => $c['accountId'] === ($_GET['accountId'] ?? '')))]);
if (preg_match('#^/posts/(.+)$#', $p, $x) && $m === 'GET') $go(isset($st['posts'][$x[1]]) ? ['post' => $st['posts'][$x[1]]] : ['error' => 'no'], isset($st['posts'][$x[1]]) ? 200 : 404);
if (str_ends_with($p, '/messages') && $m === 'GET') $go(['messages' => [['id' => 'm1', 'message' => 'سلام', 'direction' => 'incoming', 'sentAt' => date('c')]]]);
$go(['success' => true, 'data' => ['messageId' => 'x1'], 'post' => ['status' => 'published', '_id' => 'p1'], 'ok' => true]);

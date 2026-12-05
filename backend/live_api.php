<?php
declare(strict_types=1);

header('Content-Type: application/json; charset=utf-8');
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type');
header('Cache-Control: no-store, no-cache, must-revalidate, max-age=0');

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(204);
    exit;
}

$dataDir = __DIR__ . '/data';
if (!is_dir($dataDir) && !mkdir($dataDir, 0755, true) && !is_dir($dataDir)) {
    http_response_code(500);
    echo json_encode(['ok' => false, 'error' => '無法建立資料儲存目錄'], JSON_UNESCAPED_UNICODE);
    exit;
}

function sanitize_session_id(?string $raw): string {
    if ($raw === null) {
        return '';
    }
    $clean = preg_replace('/[^a-zA-Z0-9_-]/', '', trim($raw));
    return substr($clean ?? '', 0, 64);
}

if ($_SERVER['REQUEST_METHOD'] === 'GET') {
    $sessionId = sanitize_session_id($_GET['id'] ?? null);
    if ($sessionId === '') {
        http_response_code(400);
        echo json_encode(['ok' => false, 'error' => '缺少有效的追蹤代碼 id'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $filePath = $dataDir . '/' . $sessionId . '.json';
    if (!is_file($filePath)) {
        http_response_code(404);
        echo json_encode(['ok' => false, 'error' => '尚未收到此行程的定位資料'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $fp = fopen($filePath, 'rb');
    if ($fp === false) {
        http_response_code(500);
        echo json_encode(['ok' => false, 'error' => '無法讀取追蹤檔案'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    if (flock($fp, LOCK_SH)) {
        $content = stream_get_contents($fp);
        flock($fp, LOCK_UN);
        fclose($fp);
        if ($content === false || trim($content) === '') {
            http_response_code(404);
            echo json_encode(['ok' => false, 'error' => '定位資料尚未寫入完成'], JSON_UNESCAPED_UNICODE);
            exit;
        }
        echo $content;
        exit;
    }

    fclose($fp);
    http_response_code(503);
    echo json_encode(['ok' => false, 'error' => '檔案鎖定逾時'], JSON_UNESCAPED_UNICODE);
    exit;
}

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    $rawBody = file_get_contents('php://input');
    $payload = json_decode($rawBody ?: '', true);
    if (!is_array($payload)) {
        http_response_code(400);
        echo json_encode(['ok' => false, 'error' => '無效的 JSON 請求內容'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $sessionId = sanitize_session_id(isset($payload['sessionId']) ? (string)$payload['sessionId'] : null);
    if ($sessionId === '') {
        http_response_code(400);
        echo json_encode(['ok' => false, 'error' => '缺少有效的 sessionId'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $filePath = $dataDir . '/' . $sessionId . '.json';
    $fp = fopen($filePath, 'c+b');
    if ($fp === false) {
        http_response_code(500);
        echo json_encode(['ok' => false, 'error' => '無法開啟追蹤檔案'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    if (!flock($fp, LOCK_EX)) {
        fclose($fp);
        http_response_code(503);
        echo json_encode(['ok' => false, 'error' => '無法取得檔案鎖定'], JSON_UNESCAPED_UNICODE);
        exit;
    }

    $existingRaw = stream_get_contents($fp);
    $existing = is_string($existingRaw) && trim($existingRaw) !== ''
        ? json_decode($existingRaw, true)
        : null;
    if (!is_array($existing)) {
        $existing = [];
    }

    $now = time();
    $status = ($payload['status'] ?? 'active') === 'finished' ? 'finished' : 'active';
    $startedAt = isset($existing['startedAt'])
        ? (int)$existing['startedAt']
        : (int)($payload['startedAt'] ?? $now);
    $updatedAt = (int)($payload['updatedAt'] ?? $now);
    $elapsedSeconds = isset($payload['elapsedSeconds'])
        ? max(0, (int)$payload['elapsedSeconds'])
        : max(0, $updatedAt - $startedAt);

    $incomingPoints = [];
    if (isset($payload['points']) && is_array($payload['points'])) {
        foreach ($payload['points'] as $pt) {
            if (is_array($pt) && isset($pt['lat'], $pt['lng'])) {
                $incomingPoints[] = [
                    'lat' => (float)$pt['lat'],
                    'lng' => (float)$pt['lng'],
                    'ts' => isset($pt['ts']) ? (int)$pt['ts'] : $updatedAt,
                ];
            }
        }
    }

    $points = !empty($incomingPoints)
        ? $incomingPoints
        : (isset($existing['points']) && is_array($existing['points']) ? $existing['points'] : []);

    $lat = isset($payload['lat']) ? (float)$payload['lat'] : ($existing['lat'] ?? null);
    $lng = isset($payload['lng']) ? (float)$payload['lng'] : ($existing['lng'] ?? null);

    if ($lat !== null && $lng !== null) {
        $last = !empty($points) ? $points[count($points) - 1] : null;
        if ($last === null || abs((float)$last['lat'] - $lat) > 1e-7 || abs((float)$last['lng'] - $lng) > 1e-7) {
            $points[] = ['lat' => $lat, 'lng' => $lng, 'ts' => $updatedAt];
        }
    }

    $record = [
        'ok' => true,
        'sessionId' => $sessionId,
        'athleteName' => mb_substr(trim((string)($payload['athleteName'] ?? $existing['athleteName'] ?? 'EnduranceAI 跑者')), 0, 40),
        'activityType' => mb_substr(trim((string)($payload['activityType'] ?? $existing['activityType'] ?? 'Run')), 0, 24),
        'status' => $status,
        'startedAt' => $startedAt,
        'updatedAt' => $updatedAt,
        'elapsedSeconds' => $elapsedSeconds,
        'distanceMeters' => (float)($payload['distanceMeters'] ?? $existing['distanceMeters'] ?? 0),
        'speedMps' => (float)($payload['speedMps'] ?? $existing['speedMps'] ?? 0),
        'lat' => $lat,
        'lng' => $lng,
        'points' => $points,
    ];

    ftruncate($fp, 0);
    rewind($fp);
    fwrite($fp, json_encode($record, JSON_UNESCAPED_UNICODE));
    fflush($fp);
    flock($fp, LOCK_UN);
    fclose($fp);

    echo json_encode([
        'ok' => true,
        'sessionId' => $sessionId,
        'status' => $status,
        'pointCount' => count($points),
    ], JSON_UNESCAPED_UNICODE);
    exit;
}

http_response_code(405);
echo json_encode(['ok' => false, 'error' => '不支援的 HTTP 請求方法'], JSON_UNESCAPED_UNICODE);

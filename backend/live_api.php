<?php
header('Content-Type: application/json; charset=utf-8');
$raw = file_get_contents('php://input');
$data = json_decode($raw, true);
if (!$data || empty($data['sessionId'])) {
    http_response_code(400);
    echo json_encode(['error' => 'Invalid payload']);
    exit;
}

$id = preg_replace('/[^a-zA-Z0-9_-]/', '', $data['sessionId']);
$dir = __DIR__ . '/data';
if (!is_dir($dir)) mkdir($dir, 0755, true);
$file = "$dir/$id.json";

$fp = fopen($file, 'c+');
flock($fp, LOCK_EX);
$existing = json_decode(stream_get_contents($fp), true) ?: ['points' => [], 'status' => 'active'];

if (!empty($data['lat']) && !empty($data['lng'])) {
    $existing['points'][] = [
        'lat' => (float)$data['lat'],
        'lng' => (float)$data['lng'],
        'time' => date('Y-m-d H:i:s'),
    ];
    $existing['lastLat'] = (float)$data['lat'];
    $existing['lastLng'] = (float)$data['lng'];
}
if (!empty($data['status'])) {
    $existing['status'] = $data['status'];
}
$existing['updatedAt'] = date('Y-m-d H:i:s');

ftruncate($fp, 0);
rewind($fp);
fwrite($fp, json_encode($existing, JSON_UNESCAPED_UNICODE));
fflush($fp);
flock($fp, LOCK_UN);
fclose($fp);

// 若為啟動且有填寫親友 Email，發送通知信
if (($data['action'] ?? '') === 'start' && !empty($data['notifyEmails'])) {
    $shareUrl = $data['shareUrl'] ?? '';
    $gmapUrl = $data['googleMapUrl'] ?? '';
    $subject = '=?UTF-8?B?' . base64_encode('【EnduranceAI 即時報平安】運動已開始，點擊查看即時地圖') . '?=';
    $body = "您好，您的親友剛剛開始戶外運動並開啟了即時位置追蹤。\n\n"
          . "📍 即時動態軌跡網頁：\n$shareUrl\n\n"
          . "🗺️ 直接在 Google Maps 開啟目前位置：\n$gmapUrl\n\n"
          . "系統將於運動結束時自動停止位置分享。";
    $headers = "Content-Type: text/plain; charset=UTF-8\r\n";
    foreach (explode(',', $data['notifyEmails']) as $email) {
        $to = filter_var(trim($email), FILTER_VALIDATE_EMAIL);
        if ($to) @mail($to, $subject, $body, $headers);
    }
}

echo json_encode(['ok' => true, 'sessionId' => $id]);
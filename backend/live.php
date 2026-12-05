<?php
$id = preg_replace('/[^a-zA-Z0-9_-]/', '', $_GET['id'] ?? '');
$file = __DIR__ . "/data/$id.json";
$state = file_exists($file) ? json_decode(file_get_contents($file), true) : null;
$lat = $state['lastLat'] ?? 24.0518;
$lng = $state['lastLng'] ?? 120.4313;
$status = $state['status'] ?? 'unknown';
?>
<!DOCTYPE html>
<html lang="zh-Hant">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>EnduranceAI 親友即時位置追蹤</title>
  <link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" />
  <style>
    body { margin: 0; font-family: sans-serif; display: flex; flex-direction: column; height: 100vh; }
    header { background: #FC5200; color: #fff; padding: 12px 16px; display: flex; justify-content: space-between; align-items: center; }
    #map { flex: 1; }
    .btn { background: #fff; color: #FC5200; padding: 6px 12px; border-radius: 6px; text-decoration: none; font-weight: bold; font-size: 13px; }
  </style>
</head>
<body>
  <header>
    <div>
      <strong>EnduranceAI 即時追蹤</strong>
      <div style="font-size:12px;">狀態：<?= $status === 'finished' ? '✅ 已安全結束運動' : '🟢 運動進行中（每5秒更新）' ?></div>
    </div>
    <a class="btn" target="_blank" href="https://www.google.com/maps?q=<?= $lat ?>,<?= $lng ?>">在 Google Maps 開啟</a>
  </header>
  <div id="map"></div>
  <script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"></script>
  <script>
    const map = L.map('map').setView([<?= $lat ?>, <?= $lng ?>], 15);
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', { attribution: '© OpenStreetMap' }).addTo(map);
    const pts = <?= json_encode(array_map(fn($p) => [$p['lat'], $p['lng']], $state['points'] ?? [])) ?>;
    if (pts.length > 0) {
      L.polyline(pts, { color: '#FC5200', weight: 5 }).addTo(map);
      L.marker(pts[pts.length - 1]).addTo(map);
    }
    <?php if ($status !== 'finished'): ?>
    setTimeout(() => location.reload(), 5000);
    <?php endif; ?>
  </script>
</body>
</html>
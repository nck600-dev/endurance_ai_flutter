<?php
declare(strict_types=1);

$rawId = $_GET['id'] ?? '';
$sessionId = substr(preg_replace('/[^a-zA-Z0-9_-]/', '', (string)$rawId) ?? '', 0, 64);
?>
<!DOCTYPE html>
<html lang="zh-Hant">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>EnduranceAI LiveTrack 即時位置追蹤</title>
  <link
    rel="stylesheet"
    href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css"
    crossorigin=""
  />
  <style>
    * { box-sizing: border-box; }
    body {
      margin: 0;
      font-family: -apple-system, BlinkMacSystemFont, "Noto Sans TC", "Segoe UI", sans-serif;
      background: #f7f7fa;
      color: #1f2937;
      display: flex;
      flex-direction: column;
      height: 100dvh;
    }
    .topbar {
      background: #ffffff;
      border-bottom: 1px solid #e5e7eb;
      padding: 12px 16px;
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 10px;
      z-index: 1000;
    }
    .brand {
      display: flex;
      align-items: center;
      gap: 10px;
      min-width: 0;
    }
    .brand-badge {
      background: #fc5200;
      color: #ffffff;
      font-weight: 800;
      font-size: 12px;
      padding: 4px 8px;
      border-radius: 8px;
      flex-shrink: 0;
    }
    .athlete-title {
      font-weight: 700;
      font-size: 15px;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .status-pill {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      font-size: 12.5px;
      font-weight: 700;
      padding: 5px 10px;
      border-radius: 999px;
      flex-shrink: 0;
      background: #ecfdf5;
      color: #047857;
    }
    .status-pill.finished {
      background: #f3f4f6;
      color: #374151;
    }
    .status-pill.waiting {
      background: #fff7ed;
      color: #c2410c;
    }
    .dot {
      width: 8px;
      height: 8px;
      border-radius: 50%;
      background: currentColor;
    }
    .status-pill.active .dot {
      animation: pulse 1.4s infinite;
    }
    @keyframes pulse {
      0%, 100% { opacity: 1; transform: scale(1); }
      50% { opacity: 0.35; transform: scale(1.3); }
    }
    #map {
      flex: 1;
      width: 100%;
      min-height: 260px;
    }
    .stats-panel {
      background: #ffffff;
      border-top: 1px solid #e5e7eb;
      padding: 12px 16px 16px;
      display: grid;
      grid-template-columns: repeat(4, 1fr);
      gap: 10px;
      z-index: 1000;
    }
    .stat-card {
      background: #f7f7fa;
      border-radius: 12px;
      padding: 8px 10px;
      text-align: center;
    }
    .stat-label {
      font-size: 11px;
      color: #6b7280;
      margin-bottom: 3px;
    }
    .stat-value {
      font-size: 16px;
      font-weight: 800;
      color: #111827;
    }
    .controls-row {
      grid-column: 1 / -1;
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-size: 12px;
      color: #6b7280;
      padding-top: 2px;
    }
    .follow-toggle {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      cursor: pointer;
      color: #fc5200;
      font-weight: 600;
    }
    .live-dot-icon {
      width: 18px;
      height: 18px;
      border-radius: 50%;
      background: #e11d48;
      border: 3px solid #ffffff;
      box-shadow: 0 0 0 4px rgba(225, 29, 72, 0.28);
    }
    @media (max-width: 600px) {
      .stats-panel { grid-template-columns: repeat(2, 1fr); }
    }
  </style>
</head>
<body>
  <header class="topbar">
    <div class="brand">
      <span class="brand-badge">LiveTrack</span>
      <span class="athlete-title" id="athleteTitle">載入即時位置中...</span>
    </div>
    <span class="status-pill waiting" id="statusPill">
      <span class="dot"></span>
      <span id="statusText">等待定位</span>
    </span>
  </header>

  <div id="map"></div>

  <section class="stats-panel">
    <div class="stat-card">
      <div class="stat-label">已過時間</div>
      <div class="stat-value" id="elapsedVal">00:00:00</div>
    </div>
    <div class="stat-card">
      <div class="stat-label">累計距離</div>
      <div class="stat-value" id="distanceVal">0.00 km</div>
    </div>
    <div class="stat-card">
      <div class="stat-label" id="speedLabel">即時配速／速度</div>
      <div class="stat-value" id="speedVal">--</div>
    </div>
    <div class="stat-card">
      <div class="stat-label">最後更新</div>
      <div class="stat-value" id="updatedVal">--</div>
    </div>
    <div class="controls-row">
      <span id="hintText">每 5 秒自動向伺服器更新位置</span>
      <label class="follow-toggle">
        <input type="checkbox" id="followToggle" checked />
        自動跟隨最新位置
      </label>
    </div>
  </section>

  <script
    src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js"
    crossorigin=""
  ></script>
  <script>
    const sessionId = <?= json_encode($sessionId, JSON_UNESCAPED_UNICODE) ?>;

    const map = L.map('map').setView([25.033964, 121.564468], 15);
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; OpenStreetMap contributors'
    }).addTo(map);

    const redIcon = L.divIcon({
      className: '',
      html: '<div class="live-dot-icon"></div>',
      iconSize: [18, 18],
      iconAnchor: [9, 9]
    });

    let marker = null;
    let polyline = L.polyline([], { color: '#fc5200', weight: 5, opacity: 0.9 }).addTo(map);
    let pollTimer = null;
    let firstFix = true;

    const typeMap = {
      Run: '跑步',
      Ride: '單車騎乘',
      Hike: '健行',
      Walk: '健走'
    };

    function formatDuration(sec) {
      const s = Math.max(0, Math.floor(sec || 0));
      const h = String(Math.floor(s / 3600)).padStart(2, '0');
      const m = String(Math.floor((s % 3600) / 60)).padStart(2, '0');
      const r = String(s % 60).padStart(2, '0');
      return `${h}:${m}:${r}`;
    }

    function formatSpeedOrPace(type, speedMps) {
      if (!speedMps || speedMps <= 0.2) return '--';
      if (type === 'Ride') {
        return `${(speedMps * 3.6).toFixed(1)} km/h`;
      }
      const secPerKm = 1000 / speedMps;
      const min = Math.floor(secPerKm / 60);
      const sec = Math.round(secPerKm % 60);
      return `${min}'${String(sec).padStart(2, '0')}"/km`;
    }

    async function fetchLatest() {
      if (!sessionId) {
        document.getElementById('athleteTitle').textContent = '無效的追蹤連結';
        document.getElementById('statusText').textContent = '缺少 id 參數';
        document.getElementById('hintText').textContent = '請確認連結是否完整（live.php?id=...）';
        return;
      }

      try {
        const resp = await fetch(`live_api.php?id=${encodeURIComponent(sessionId)}&t=${Date.now()}`, {
          cache: 'no-store'
        });
        if (!resp.ok) {
          document.getElementById('statusText').textContent = '等待發送座標';
          return;
        }
        const data = await resp.json();
        if (!data || !data.ok) return;

        const sportLabel = typeMap[data.activityType] || data.activityType || '運動';
        document.getElementById('athleteTitle').textContent = `${data.athleteName || '運動員'}・${sportLabel}`;

        const pill = document.getElementById('statusPill');
        const statusText = document.getElementById('statusText');
        if (data.status === 'finished') {
          pill.className = 'status-pill finished';
          statusText.textContent = '已安全結束';
          document.getElementById('hintText').textContent = '本次即時分享已結束';
          if (pollTimer) {
            clearInterval(pollTimer);
            pollTimer = null;
          }
        } else {
          pill.className = 'status-pill active';
          statusText.textContent = '進行中';
        }

        document.getElementById('elapsedVal').textContent = formatDuration(data.elapsedSeconds);
        document.getElementById('distanceVal').textContent = `${((data.distanceMeters || 0) / 1000).toFixed(2)} km`;
        document.getElementById('speedLabel').textContent = data.activityType === 'Ride' ? '即時時速' : '即時配速';
        document.getElementById('speedVal').textContent = formatSpeedOrPace(data.activityType, data.speedMps);

        if (data.updatedAt) {
          const dt = new Date(data.updatedAt * 1000);
          document.getElementById('updatedVal').textContent = dt.toLocaleTimeString('zh-TW', { hour12: false });
        }

        const latLngs = Array.isArray(data.points)
          ? data.points
              .filter(p => typeof p.lat === 'number' && typeof p.lng === 'number')
              .map(p => [p.lat, p.lng])
          : [];

        if (latLngs.length > 0) {
          polyline.setLatLngs(latLngs);
        }

        const currentPos = (typeof data.lat === 'number' && typeof data.lng === 'number')
          ? [data.lat, data.lng]
          : (latLngs.length > 0 ? latLngs[latLngs.length - 1] : null);

        if (currentPos) {
          if (!marker) {
            marker = L.marker(currentPos, { icon: redIcon }).addTo(map);
          } else {
            marker.setLatLng(currentPos);
          }
          if (firstFix || document.getElementById('followToggle').checked) {
            map.setView(currentPos, firstFix ? 16 : map.getZoom(), { animate: true });
            firstFix = false;
          }
        }
      } catch (err) {
        document.getElementById('hintText').textContent = '連線暫時不穩，5 秒後自動重試...';
      }
    }

    fetchLatest();
    if (sessionId) {
      pollTimer = setInterval(fetchLatest, 5000);
    }
  </script>
</body>
</html>

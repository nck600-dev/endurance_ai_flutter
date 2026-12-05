import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 背景服務入口點：持續接收 GPS 串流並定時 POST 至 LiveTrack 後端 API。
@pragma('vm:entry-point')
Future<void> onLiveTrackBackgroundStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();

  StreamSubscription<Position>? positionSub;
  Timer? uploadTimer;

  String sessionId = '';
  String apiUrl = '';
  String athleteName = 'EnduranceAI 運動員';
  String activityType = 'Run';
  DateTime? startedAt;
  double totalDistanceMeters = 0;
  Position? lastPosition;
  final points = <Map<String, dynamic>>[];

  Future<void> postPayload(String status) async {
    if (apiUrl.trim().isEmpty || sessionId.isEmpty) return;

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final startSec =
        (startedAt ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final payload = {
      'sessionId': sessionId,
      'athleteName': athleteName,
      'activityType': activityType,
      'status': status,
      'startedAt': startSec,
      'updatedAt': nowSec,
      'elapsedSeconds': (nowSec - startSec).clamp(0, 86400 * 7),
      'distanceMeters': double.parse(totalDistanceMeters.toStringAsFixed(1)),
      if (lastPosition != null) 'lat': lastPosition!.latitude,
      if (lastPosition != null) 'lng': lastPosition!.longitude,
      if (lastPosition != null)
        'speedMps': lastPosition!.speed < 0 ? 0.0 : lastPosition!.speed,
      if (lastPosition != null) 'altitude': lastPosition!.altitude,
      'points': points,
    };

    try {
      await http
          .post(
            Uri.parse(apiUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // 背景上傳遇短暫斷網時保留軌跡於下次定時一併補送
    }
  }

  service.on('startTracking').listen((event) async {
    if (event == null) return;
    sessionId = event['sessionId']?.toString() ?? '';
    apiUrl = event['apiUrl']?.toString() ?? '';
    athleteName = event['athleteName']?.toString() ?? 'EnduranceAI 運動員';
    activityType = event['activityType']?.toString() ?? 'Run';
    startedAt = DateTime.now();
    totalDistanceMeters = 0;
    lastPosition = null;
    points.clear();

    await positionSub?.cancel();
    uploadTimer?.cancel();

    const locationSettings = LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 3,
    );

    positionSub = Geolocator.getPositionStream(
      locationSettings: locationSettings,
    ).listen((pos) {
      if (lastPosition != null) {
        final delta = Geolocator.distanceBetween(
          lastPosition!.latitude,
          lastPosition!.longitude,
          pos.latitude,
          pos.longitude,
        );
        if (delta >= 1 && delta <= 500) {
          totalDistanceMeters += delta;
        }
      }
      lastPosition = pos;
      points.add({
        'lat': pos.latitude,
        'lng': pos.longitude,
        'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      });

      service.invoke('locationUpdate', {
        'lat': pos.latitude,
        'lng': pos.longitude,
        'speedMps': pos.speed < 0 ? 0.0 : pos.speed,
        'distanceMeters': totalDistanceMeters,
      });
    });

    // 每 5 秒向後端更新一次即時座標
    uploadTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      await postPayload('active');
    });
  });

  service.on('stopTracking').listen((_) async {
    await positionSub?.cancel();
    positionSub = null;
    uploadTimer?.cancel();
    uploadTimer = null;

    await postPayload('finished');
    service.invoke('trackingStopped');
    await service.stopSelf();
  });
}

@pragma('vm:entry-point')
Future<bool> onLiveTrackIosBackground(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  return true;
}

/// 封裝 LiveTrack 權限檢查、背景 GPS 串流控制與後端 URL 管理。
class LiveTrackService {
  static const _kApiEndpointKey = 'livetrack_api_url';
  static const _kViewerBaseUrlKey = 'livetrack_viewer_url';
  static const _kAthleteNameKey = 'livetrack_athlete_name';

  static bool _serviceConfigured = false;

  /// 初始化背景定位服務（於 App 啟動或開始追蹤前呼叫）。
  static Future<void> initializeBackgroundService() async {
    if (_serviceConfigured) return;
    final service = FlutterBackgroundService();
    await service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onLiveTrackBackgroundStart,
        autoStart: false,
        isForegroundMode: true,
        notificationChannelId: 'endurance_ai_livetrack',
        initialNotificationTitle: 'EnduranceAI 即時位置追蹤中',
        initialNotificationContent: '正在背景持續記錄運動軌跡並分享給親友',
        foregroundServiceNotificationId: 8801,
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onLiveTrackBackgroundStart,
        onBackground: onLiveTrackIosBackground,
      ),
    );
    _serviceConfigured = true;
  }

  Future<LiveTrackConfig> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return LiveTrackConfig(
      apiUrl: (prefs.getString(_kApiEndpointKey) ?? '').trim(),
      viewerBaseUrl: (prefs.getString(_kViewerBaseUrlKey) ?? '').trim(),
      athleteName: (prefs.getString(_kAthleteNameKey) ?? 'EnduranceAI 跑者').trim(),
    );
  }

  Future<void> saveConfig({
    required String apiUrl,
    required String viewerBaseUrl,
    required String athleteName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiEndpointKey, apiUrl.trim());
    await prefs.setString(_kViewerBaseUrlKey, viewerBaseUrl.trim());
    await prefs.setString(_kAthleteNameKey, athleteName.trim());
  }

  /// 產生唯一的 LiveTrack Session ID。
  String generateSessionId() {
    final rand = Random.secure();
    final hex = List.generate(
      6,
      (_) => rand.nextInt(16).toRadixString(16),
    ).join();
    return 'lt_${DateTime.now().millisecondsSinceEpoch}_$hex';
  }

  /// 組合親友免裝 App 觀看網址（`live.php?id=xxx`）。
  String buildShareUrl(LiveTrackConfig config, String sessionId) {
    var base = config.viewerBaseUrl.trim();
    if (base.isEmpty && config.apiUrl.isNotEmpty) {
      base = config.apiUrl.replaceAll('live_api.php', 'live.php');
    }
    if (base.isEmpty) return '';

    final uri = Uri.tryParse(base);
    if (uri == null) return '$base?id=$sessionId';

    final params = Map<String, String>.from(uri.queryParameters);
    params['id'] = sessionId;
    return uri.replace(queryParameters: params).toString();
  }

  /// 檢查並請求 GPS 定位權限。
  Future<LocationPermissionResult> ensureLocationPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return const LocationPermissionResult(
        granted: false,
        message: '請先開啟手機的 GPS 定位服務。',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      return const LocationPermissionResult(
        granted: false,
        message: '您未授予位置權限，無法啟動即時位置追蹤。',
      );
    }

    if (permission == LocationPermission.deniedForever) {
      return const LocationPermissionResult(
        granted: false,
        message: '位置權限已被永久拒絕，請至系統設定開啟 EnduranceAI 的定位權限。',
        permanentlyDenied: true,
      );
    }

    return const LocationPermissionResult(
      granted: true,
      message: '已取得定位權限',
    );
  }

  Future<LatLng?> getCurrentLatLng() async {
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 8),
        ),
      );
      return LatLng(pos.latitude, pos.longitude);
    } catch (_) {
      return null;
    }
  }

  /// 啟動背景追蹤服務並通知開始傳送座標。
  Future<void> startBackgroundTracking({
    required String sessionId,
    required LiveTrackConfig config,
    required String activityType,
  }) async {
    await initializeBackgroundService();
    final service = FlutterBackgroundService();
    final isRunning = await service.isRunning();
    if (!isRunning) {
      await service.startService();
      // 等待背景 isolate 完成啟動監聽
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    service.invoke('startTracking', {
      'sessionId': sessionId,
      'apiUrl': config.apiUrl,
      'athleteName': config.athleteName,
      'activityType': activityType,
    });
  }

  /// 直接發送座標或結束狀態至後端 API（用於啟動初期首筆座標與結束時確保送達 `finished`）。
  Future<void> postLiveState({
    required String apiUrl,
    required String sessionId,
    required String athleteName,
    required String activityType,
    required String status,
    required DateTime startedAt,
    required double distanceMeters,
    required List<LatLng> points,
    double speedMps = 0,
  }) async {
    if (apiUrl.trim().isEmpty || sessionId.isEmpty) return;

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final startSec = startedAt.millisecondsSinceEpoch ~/ 1000;
    final lastPt = points.isNotEmpty ? points.last : null;

    final body = {
      'sessionId': sessionId,
      'athleteName': athleteName,
      'activityType': activityType,
      'status': status,
      'startedAt': startSec,
      'updatedAt': nowSec,
      'elapsedSeconds': (nowSec - startSec).clamp(0, 86400 * 7),
      'distanceMeters': double.parse(distanceMeters.toStringAsFixed(1)),
      if (lastPt != null) 'lat': lastPt.latitude,
      if (lastPt != null) 'lng': lastPt.longitude,
      'speedMps': speedMps,
      'points': points
          .map((p) => {
                'lat': p.latitude,
                'lng': p.longitude,
                'ts': nowSec,
              })
          .toList(growable: false),
    };

    final resp = await http
        .post(
          Uri.parse(apiUrl.trim()),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 10));

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('LiveTrack 伺服器回傳錯誤（HTTP ${resp.statusCode}）');
    }
  }

  Future<void> stopBackgroundTracking() async {
    final service = FlutterBackgroundService();
    if (await service.isRunning()) {
      service.invoke('stopTracking');
    }
  }
}

class LiveTrackConfig {
  final String apiUrl;
  final String viewerBaseUrl;
  final String athleteName;

  const LiveTrackConfig({
    required this.apiUrl,
    required this.viewerBaseUrl,
    required this.athleteName,
  });

  bool get isConfigured => apiUrl.isNotEmpty;
}

class LocationPermissionResult {
  final bool granted;
  final String message;
  final bool permanentlyDenied;

  const LocationPermissionResult({
    required this.granted,
    required this.message,
    this.permanentlyDenied = false,
  });
}

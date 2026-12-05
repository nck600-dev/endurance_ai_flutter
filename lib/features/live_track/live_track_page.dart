import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/live_track_service.dart';

/// 即時追蹤分頁：地圖顯示位置與移動軌跡，一鍵啟動背景追蹤與分享親友觀看連結。
class LiveTrackPage extends StatefulWidget {
  final VoidCallback onOpenProfile;

  const LiveTrackPage({super.key, required this.onOpenProfile});

  @override
  State<LiveTrackPage> createState() => _LiveTrackPageState();
}

class _LiveTrackPageState extends State<LiveTrackPage> {
  final LiveTrackService _liveTrackService = LiveTrackService();
  final MapController _mapController = MapController();

  bool _isTracking = false;
  bool _isBusy = false;
  String _selectedType = 'Run';
  String? _sessionId;
  String? _shareUrl;
  DateTime? _startedAt;
  int _elapsedSeconds = 0;
  double _distanceMeters = 0;
  double _currentSpeedMps = 0;
  LatLng _currentCenter = const LatLng(25.033964, 121.564468);
  bool _hasGpsFix = false;
  final List<LatLng> _trackPoints = [];

  LiveTrackConfig _config = const LiveTrackConfig(
    apiUrl: '',
    viewerBaseUrl: '',
    athleteName: 'EnduranceAI 跑者',
  );

  Timer? _clockTimer;
  StreamSubscription<Map<String, dynamic>?>? _bgLocationSub;
  StreamSubscription<Position>? _fgPositionSub;

  @override
  void initState() {
    super.initState();
    _initLocationPreview();
  }

  Future<void> _initLocationPreview() async {
    final cfg = await _liveTrackService.loadConfig();
    if (!mounted) return;
    setState(() => _config = cfg);

    final perm = await _liveTrackService.ensureLocationPermission();
    if (!perm.granted) return;
    final pos = await _liveTrackService.getCurrentLatLng();
    if (!mounted || pos == null) return;
    setState(() {
      _currentCenter = pos;
      _hasGpsFix = true;
    });
    _mapController.move(pos, 16);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _bgLocationSub?.cancel();
    _fgPositionSub?.cancel();
    super.dispose();
  }

  Future<void> _startTrackingAndShare() async {
    setState(() => _isBusy = true);
    try {
      final cfg = await _liveTrackService.loadConfig();
      _config = cfg;

      if (!cfg.isConfigured) {
        if (!mounted) return;
        final goSettings = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('尚未設定 LiveTrack 後端網址'),
            content: const Text(
              '請先前往「個人設定」填入後端 live_api.php 與親友觀看 live.php 網址，才能將即時位置分享給親友。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('前往設定'),
              ),
            ],
          ),
        );
        if (goSettings == true) {
          widget.onOpenProfile();
        }
        return;
      }

      final perm = await _liveTrackService.ensureLocationPermission();
      if (!perm.granted) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(perm.message),
            action: perm.permanentlyDenied
                ? SnackBarAction(
                    label: '系統設定',
                    onPressed: Geolocator.openAppSettings,
                  )
                : null,
          ),
        );
        return;
      }

      final sessionId = _liveTrackService.generateSessionId();
      final shareUrl = _liveTrackService.buildShareUrl(cfg, sessionId);
      final initialPos = await _liveTrackService.getCurrentLatLng();
      final now = DateTime.now();

      setState(() {
        _isTracking = true;
        _sessionId = sessionId;
        _shareUrl = shareUrl;
        _startedAt = now;
        _elapsedSeconds = 0;
        _distanceMeters = 0;
        _currentSpeedMps = 0;
        _trackPoints.clear();
        if (initialPos != null) {
          _currentCenter = initialPos;
          _hasGpsFix = true;
          _trackPoints.add(initialPos);
        }
      });

      if (initialPos != null) {
        _mapController.move(initialPos, 16.5);
        await _liveTrackService.postLiveState(
          apiUrl: cfg.apiUrl,
          sessionId: sessionId,
          athleteName: cfg.athleteName,
          activityType: _selectedType,
          status: 'active',
          startedAt: now,
          distanceMeters: 0,
          points: _trackPoints,
        );
      }

      await _liveTrackService.startBackgroundTracking(
        sessionId: sessionId,
        config: cfg,
        activityType: _selectedType,
      );

      _subscribeStreams(cfg, sessionId, now);

      if (shareUrl.isNotEmpty) {
        await Share.share(
          '我正在使用 EnduranceAI 進行即時運動追蹤，點開連結即可在地圖上觀看我的即時位置與路線：\n$shareUrl',
          subject: 'EnduranceAI 即時位置分享',
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('啟動即時追蹤失敗：$e')),
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _subscribeStreams(
    LiveTrackConfig cfg,
    String sessionId,
    DateTime startedAt,
  ) {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_isTracking) return;
      setState(() {
        _elapsedSeconds = DateTime.now().difference(startedAt).inSeconds;
      });
    });

    _bgLocationSub?.cancel();
    _bgLocationSub =
        FlutterBackgroundService().on('locationUpdate').listen((event) {
      if (!mounted || !_isTracking || event == null) return;
      final lat = (event['lat'] as num?)?.toDouble();
      final lng = (event['lng'] as num?)?.toDouble();
      final speed = (event['speedMps'] as num?)?.toDouble() ?? 0;
      final dist = (event['distanceMeters'] as num?)?.toDouble();
      if (lat == null || lng == null) return;

      final pt = LatLng(lat, lng);
      setState(() {
        _currentCenter = pt;
        _hasGpsFix = true;
        _currentSpeedMps = speed;
        if (dist != null && dist > _distanceMeters) {
          _distanceMeters = dist;
        }
        if (_trackPoints.isEmpty ||
            _trackPoints.last.latitude != pt.latitude ||
            _trackPoints.last.longitude != pt.longitude) {
          _trackPoints.add(pt);
        }
      });
      _mapController.move(pt, _mapController.camera.zoom);
    });

    // 前景同步保底串流，確保 App 在前景時地圖更新與距離顯示更即時
    _fgPositionSub?.cancel();
    _fgPositionSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 4,
      ),
    ).listen((pos) {
      if (!mounted || !_isTracking) return;
      final pt = LatLng(pos.latitude, pos.longitude);
      setState(() {
        final isNewPoint = _trackPoints.isEmpty ||
            _trackPoints.last.latitude != pt.latitude ||
            _trackPoints.last.longitude != pt.longitude;
        if (isNewPoint) {
          if (_trackPoints.isNotEmpty) {
            final delta = Geolocator.distanceBetween(
              _trackPoints.last.latitude,
              _trackPoints.last.longitude,
              pt.latitude,
              pt.longitude,
            );
            if (delta >= 1 && delta <= 500) {
              _distanceMeters += delta;
            }
          }
          _trackPoints.add(pt);
        }
        _currentCenter = pt;
        _hasGpsFix = true;
        _currentSpeedMps = pos.speed < 0 ? 0 : pos.speed;
      });
      _mapController.move(pt, _mapController.camera.zoom);
    });
  }

  Future<void> _stopTracking() async {
    setState(() => _isBusy = true);
    try {
      _clockTimer?.cancel();
      await _bgLocationSub?.cancel();
      await _fgPositionSub?.cancel();

      await _liveTrackService.stopBackgroundTracking();

      if (_config.isConfigured && _sessionId != null && _startedAt != null) {
        await _liveTrackService.postLiveState(
          apiUrl: _config.apiUrl,
          sessionId: _sessionId!,
          athleteName: _config.athleteName,
          activityType: _selectedType,
          status: 'finished',
          startedAt: _startedAt!,
          distanceMeters: _distanceMeters,
          points: _trackPoints,
          speedMps: 0,
        );
      }

      if (!mounted) return;
      setState(() {
        _isTracking = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已結束運動並通知 LiveTrack 網頁顯示「已安全結束」')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isTracking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('停止追蹤時發生錯誤：$e')),
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  String _formatElapsed(int total) {
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _formatSpeedOrPace() {
    if (_currentSpeedMps <= 0.2) return '--';
    if (_selectedType == 'Ride') {
      return '${(_currentSpeedMps * 3.6).toStringAsFixed(1)} km/h';
    }
    final secPerKm = 1000 / _currentSpeedMps;
    final min = secPerKm ~/ 60;
    final sec = (secPerKm % 60).round();
    return "$min'${sec.toString().padLeft(2, '0')}\"/km";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('即時追蹤 LiveTrack'),
        actions: [
          if (_shareUrl != null && _shareUrl!.isNotEmpty)
            IconButton(
              tooltip: '再次分享追蹤連結',
              onPressed: () => Share.share(
                'EnduranceAI 即時運動位置連結：$_shareUrl',
              ),
              icon: const Icon(Icons.share),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _currentCenter,
                    initialZoom: 15.5,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.endurance.ai',
                    ),
                    if (_trackPoints.length >= 2)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _trackPoints,
                            strokeWidth: 5,
                            color: const Color(0xFFFC5200),
                          ),
                        ],
                      ),
                    if (_hasGpsFix)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _currentCenter,
                            width: 24,
                            height: 24,
                            child: Container(
                              decoration: BoxDecoration(
                                color: _isTracking
                                    ? const Color(0xFFE11D48)
                                    : const Color(0xFF2563EB),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 3,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black26,
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: _isTracking
                                  ? Colors.green
                                  : Colors.grey.shade400,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _isTracking
                                  ? '即時追蹤中・每 5 秒背景同步座標'
                                  : (_config.isConfigured
                                      ? '後端已就緒，可一鍵啟動追蹤分享'
                                      : '尚未設定 LiveTrack 後端網址'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          if (!_config.isConfigured)
                            TextButton(
                              onPressed: widget.onOpenProfile,
                              child: const Text('去設定'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, -3),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_isTracking)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                          value: 'Run',
                          label: Text('跑步'),
                          icon: Icon(Icons.directions_run),
                        ),
                        ButtonSegment(
                          value: 'Ride',
                          label: Text('單車'),
                          icon: Icon(Icons.directions_bike),
                        ),
                        ButtonSegment(
                          value: 'Hike',
                          label: Text('健行'),
                          icon: Icon(Icons.terrain),
                        ),
                      ],
                      selected: {_selectedType},
                      onSelectionChanged: (values) {
                        setState(() => _selectedType = values.first);
                      },
                    ),
                  ),
                Row(
                  children: [
                    _LiveMetric(
                      label: '已過時間',
                      value: _formatElapsed(_elapsedSeconds),
                    ),
                    _LiveMetric(
                      label: '累計距離',
                      value:
                          '${(_distanceMeters / 1000).toStringAsFixed(2)} km',
                    ),
                    _LiveMetric(
                      label: _selectedType == 'Ride' ? '即時時速' : '即時配速',
                      value: _formatSpeedOrPace(),
                    ),
                  ],
                ),
                if (_shareUrl != null && _shareUrl!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F7FA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.link,
                          size: 18,
                          color: Color(0xFFFC5200),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _shareUrl!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        IconButton(
                          tooltip: '複製網址',
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: _shareUrl!),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已複製親友追蹤網址')),
                            );
                          },
                          icon: const Icon(Icons.copy, size: 18),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: _isTracking
                      ? FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                          ),
                          onPressed: _isBusy ? null : _stopTracking,
                          icon: const Icon(Icons.stop_circle_outlined),
                          label: const Text(
                            '結束運動並停止位置分享',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        )
                      : FilledButton.icon(
                          onPressed: _isBusy ? null : _startTrackingAndShare,
                          icon: _isBusy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.play_arrow_rounded),
                          label: const Text(
                            '開始運動並即時分享位置',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveMetric extends StatelessWidget {
  final String label;
  final String value;

  const _LiveMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

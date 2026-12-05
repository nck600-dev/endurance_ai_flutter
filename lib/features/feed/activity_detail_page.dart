import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../models/activity_record.dart';
import '../../services/gemini_service.dart';
import '../../services/strava_service.dart';

/// 單趟運動全螢幕詳情頁（含地圖軌跡、完整數據、裝備與 AI 單趟講評）。
class ActivityDetailPage extends StatefulWidget {
  final ActivityRecord activity;
  final ValueChanged<ActivityRecord>? onActivityUpdated;

  const ActivityDetailPage({
    super.key,
    required this.activity,
    this.onActivityUpdated,
  });

  @override
  State<ActivityDetailPage> createState() => _ActivityDetailPageState();
}

class _ActivityDetailPageState extends State<ActivityDetailPage> {
  final StravaService _stravaService = StravaService();
  final GeminiService _geminiService = GeminiService();

  late ActivityRecord _activity;
  bool _refreshingDetail = false;
  bool _generatingReview = false;
  GeminiResult? _reviewResult;
  String? _reviewError;

  @override
  void initState() {
    super.initState();
    _activity = widget.activity;
  }

  Future<void> _refreshFromStrava() async {
    setState(() => _refreshingDetail = true);
    try {
      final updated = await _stravaService.fetchActivityDetail(_activity);
      if (!mounted) return;
      setState(() => _activity = updated);
      widget.onActivityUpdated?.call(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已從 Strava 更新本趟完整詳情')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('無法更新詳情：$e')),
      );
    } finally {
      if (mounted) setState(() => _refreshingDetail = false);
    }
  }

  Future<void> _generateReview() async {
    setState(() {
      _generatingReview = true;
      _reviewError = null;
    });
    try {
      final result = await _geminiService.generateActivityReview(_activity);
      if (!mounted) return;
      setState(() => _reviewResult = result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _reviewError = e.toString());
    } finally {
      if (mounted) setState(() => _generatingReview = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateText = DateFormat('yyyy/MM/dd HH:mm').format(_activity.date);
    final points = _activity.routePoints;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _activity.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_activity.source.startsWith('strava'))
            IconButton(
              tooltip: '從 Strava 取得完整詳情',
              onPressed: _refreshingDetail ? null : _refreshFromStrava,
              icon: _refreshingDetail
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (points.isNotEmpty)
            SizedBox(
              height: 280,
              child: _RouteMapView(points: points, interactive: true),
            )
          else
            Container(
              height: 120,
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.map_outlined, size: 32, color: Colors.grey),
                    SizedBox(height: 6),
                    Text('此活動無 GPS 軌跡座標（如室內訓練或 CSV 匯入）'),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFC5200).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _activity.typeDisplayName,
                        style: const TextStyle(
                          color: Color(0xFFFC5200),
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      dateText,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.grey[700],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _activity.title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                _MetricsGrid(activity: _activity),
                const SizedBox(height: 16),
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: Colors.grey.shade200),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '裝備與裝置資訊',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _InfoRow(
                          icon: Icons.directions_run,
                          label: '使用裝備',
                          value: _activity.gearName ?? '未設定裝備',
                        ),
                        const Divider(height: 20),
                        _InfoRow(
                          icon: Icons.watch_outlined,
                          label: '紀錄裝置',
                          value: _activity.deviceName ?? '未記錄裝置',
                        ),
                        if (_activity.description != null &&
                            _activity.description!.trim().isNotEmpty) ...[
                          const Divider(height: 20),
                          _InfoRow(
                            icon: Icons.notes_outlined,
                            label: '活動說明',
                            value: _activity.description!.trim(),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  elevation: 0,
                  color: const Color(0xFFFFF8F4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: const BorderSide(color: Color(0xFFFFD8C2)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.auto_awesome,
                              color: Color(0xFFFC5200),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'AI 單趟訓練講評',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed:
                                _generatingReview ? null : _generateReview,
                            icon: _generatingReview
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.analytics_outlined),
                            label: Text(
                              _generatingReview
                                  ? 'AI 教練正在分析數據...'
                                  : (_reviewResult == null
                                      ? '產生 AI 單趟講評'
                                      : '重新產生 AI 講評'),
                            ),
                          ),
                        ),
                        if (_reviewError != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.red.shade200),
                            ),
                            child: Text(
                              _reviewError!,
                              style: TextStyle(color: Colors.red.shade900),
                            ),
                          ),
                        ],
                        if (_reviewResult != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.orange.shade200),
                            ),
                            child: Text(
                              _reviewResult!.usedFallback
                                  ? '使用備援模型：${_reviewResult!.modelUsed}'
                                  : '使用模型：${_reviewResult!.modelUsed}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFFC5200),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SelectableText(
                            _reviewResult!.text,
                            style: const TextStyle(height: 1.6, fontSize: 14.5),
                          ),
                        ],
                      ],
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

class _MetricsGrid extends StatelessWidget {
  final ActivityRecord activity;

  const _MetricsGrid({required this.activity});

  @override
  Widget build(BuildContext context) {
    final items = <(String, String)>[
      ('總距離', '${activity.distanceKm.toStringAsFixed(2)} km'),
      ('移動時間', activity.formattedDuration),
      (activity.paceLabel, activity.formattedPaceOrSpeed),
      ('總爬升', '${activity.elevationGainMeters.round()} m'),
      (
        '平均心率',
        activity.averageHeartrate != null
            ? '${activity.averageHeartrate!.round()} bpm'
            : '--'
      ),
      (
        '最高心率',
        activity.maxHeartrate != null
            ? '${activity.maxHeartrate!.round()} bpm'
            : '--'
      ),
      (activity.isRide ? '平均踏頻' : '平均步頻', activity.formattedCadence),
      (
        '消耗熱量',
        activity.calories != null
            ? '${activity.calories!.round()} kcal'
            : '--'
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: items.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.35,
      ),
      itemBuilder: (context, index) {
        final (label, value) = items[index];
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: const Color(0xFFFC5200)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              const SizedBox(height: 2),
              Text(value, style: const TextStyle(fontSize: 14.5)),
            ],
          ),
        ),
      ],
    );
  }
}

class _RouteMapView extends StatelessWidget {
  final List<LatLng> points;
  final bool interactive;

  const _RouteMapView({
    required this.points,
    this.interactive = false,
  });

  LatLngBounds _computeBounds(List<LatLng> pts) {
    double minLat = pts.first.latitude;
    double maxLat = pts.first.latitude;
    double minLng = pts.first.longitude;
    double maxLng = pts.first.longitude;

    for (final p in pts) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }

    // 避免單點時 bounds 面積為 0
    if ((maxLat - minLat).abs() < 0.0005) {
      minLat -= 0.001;
      maxLat += 0.001;
    }
    if ((maxLng - minLng).abs() < 0.0005) {
      minLng -= 0.001;
      maxLng += 0.001;
    }

    return LatLngBounds(LatLng(minLat, minLng), LatLng(maxLat, maxLng));
  }

  @override
  Widget build(BuildContext context) {
    final bounds = _computeBounds(points);
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.all(24),
        ),
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all : InteractiveFlag.none,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.endurance.ai',
        ),
        PolylineLayer(
          polylines: [
            Polyline(
              points: points,
              strokeWidth: 4.5,
              color: const Color(0xFFFC5200),
            ),
          ],
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: points.first,
              width: 18,
              height: 18,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.green,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
              ),
            ),
            Marker(
              point: points.last,
              width: 18,
              height: 18,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFFC5200),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

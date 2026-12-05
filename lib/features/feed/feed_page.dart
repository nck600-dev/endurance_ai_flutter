import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../../models/activity_record.dart';
import '../../services/strava_service.dart';
import 'activity_detail_page.dart';

/// 運動動態分頁：顯示 Strava / CSV 運動卡片與 OpenStreetMap 路線圖。
class FeedPage extends StatefulWidget {
  final List<ActivityRecord> activities;
  final ValueChanged<List<ActivityRecord>> onActivitiesChanged;
  final VoidCallback onOpenProfile;

  const FeedPage({
    super.key,
    required this.activities,
    required this.onActivitiesChanged,
    required this.onOpenProfile,
  });

  @override
  State<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends State<FeedPage> {
  final StravaService _stravaService = StravaService();
  String _filter = 'all';
  bool _syncing = false;

  List<ActivityRecord> get _filteredActivities {
    return switch (_filter) {
      'run' => widget.activities.where((a) => a.isRun).toList(),
      'ride' => widget.activities.where((a) => a.isRide).toList(),
      _ => widget.activities,
    };
  }

  Future<void> _syncNow() async {
    setState(() => _syncing = true);
    try {
      final status = await _stravaService.getConnectionStatus();
      List<ActivityRecord> updated;
      if (status.hasOAuthToken) {
        updated = await _stravaService.syncViaOAuth();
      } else if (status.hasWebCookie) {
        updated = await _stravaService.syncViaSavedWebCookie();
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('尚未連線 Strava，請先於「我」分頁進行 Strava 登入或匯入 CSV。'),
          ),
        );
        widget.onOpenProfile();
        return;
      }
      if (!mounted) return;
      widget.onActivitiesChanged(updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已同步 ${updated.length} 筆運動紀錄')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('同步失敗：$e')),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _openDetail(ActivityRecord record) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ActivityDetailPage(
          activity: record,
          onActivityUpdated: (updated) {
            final next = widget.activities
                .map((e) => e.id == updated.id ? updated : e)
                .toList();
            widget.onActivitiesChanged(next);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredActivities;

    return Scaffold(
      appBar: AppBar(
        title: const Text('運動動態'),
        actions: [
          IconButton(
            tooltip: '同步 Strava 活動',
            onPressed: _syncing ? null : _syncNow,
            icon: _syncing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                _FilterChipItem(
                  label: '全部 (${widget.activities.length})',
                  selected: _filter == 'all',
                  onTap: () => setState(() => _filter = 'all'),
                ),
                const SizedBox(width: 8),
                _FilterChipItem(
                  label: '跑步',
                  selected: _filter == 'run',
                  onTap: () => setState(() => _filter = 'run'),
                ),
                const SizedBox(width: 8),
                _FilterChipItem(
                  label: '單車',
                  selected: _filter == 'ride',
                  onTap: () => setState(() => _filter = 'ride'),
                ),
              ],
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? _EmptyFeedState(
                    hasAnyData: widget.activities.isNotEmpty,
                    onOpenProfile: widget.onOpenProfile,
                  )
                : RefreshIndicator(
                    onRefresh: _syncNow,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (context, index) {
                        final record = items[index];
                        return _ActivityFeedCard(
                          activity: record,
                          onTap: () => _openDetail(record),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _FilterChipItem extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChipItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: const Color(0xFFFC5200).withValues(alpha: 0.15),
      labelStyle: TextStyle(
        color: selected ? const Color(0xFFFC5200) : Colors.black87,
        fontWeight: selected ? FontWeight.w700 : FontWeight.normal,
      ),
    );
  }
}

class _ActivityFeedCard extends StatelessWidget {
  final ActivityRecord activity;
  final VoidCallback onTap;

  const _ActivityFeedCard({
    required this.activity,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('yyyy/MM/dd HH:mm').format(activity.date);
    final accent =
        activity.isRide ? const Color(0xFF0284C7) : const Color(0xFFFC5200);

    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: accent.withValues(alpha: 0.12),
                        child: Icon(
                          activity.isRide
                              ? Icons.directions_bike
                              : Icons.directions_run,
                          size: 18,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              activity.typeDisplayName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                            Text(
                              dateStr,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: Colors.grey),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    activity.title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _CardStat(
                        label: '距離',
                        value: '${activity.distanceKm.toStringAsFixed(2)} km',
                      ),
                      _CardStat(
                        label: activity.paceLabel,
                        value: activity.formattedPaceOrSpeed,
                      ),
                      _CardStat(
                        label: '時間',
                        value: activity.formattedDuration,
                      ),
                      _CardStat(
                        label: '爬升',
                        value: '${activity.elevationGainMeters.round()} m',
                      ),
                    ],
                  ),
                  if (activity.averageHeartrate != null ||
                      activity.averageCadence != null ||
                      activity.gearName != null ||
                      activity.deviceName != null) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (activity.averageHeartrate != null)
                          _MiniTag(
                            icon: Icons.favorite_border,
                            text: '${activity.averageHeartrate!.round()} bpm',
                          ),
                        if (activity.averageCadence != null)
                          _MiniTag(
                            icon: Icons.speed,
                            text: activity.formattedCadence,
                          ),
                        if (activity.gearName != null)
                          _MiniTag(
                            icon: Icons.hiking,
                            text: activity.gearName!,
                          ),
                        if (activity.deviceName != null)
                          _MiniTag(
                            icon: Icons.watch_outlined,
                            text: activity.deviceName!,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (activity.routePoints.isNotEmpty)
              SizedBox(
                height: 165,
                child: IgnorePointer(
                  child: _MiniRouteMap(
                    points: activity.routePoints,
                    lineColor: accent,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CardStat extends StatelessWidget {
  final String label;
  final String value;

  const _CardStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: Colors.grey[600])),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  final IconData icon;
  final String text;

  const _MiniTag({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: Colors.grey[700]),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(fontSize: 11.5, color: Colors.grey[800]),
          ),
        ],
      ),
    );
  }
}

class _MiniRouteMap extends StatelessWidget {
  final List<LatLng> points;
  final Color lineColor;

  const _MiniRouteMap({required this.points, required this.lineColor});

  LatLngBounds _bounds() {
    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;
    for (final p in points) {
      minLat = math.min(minLat, p.latitude);
      maxLat = math.max(maxLat, p.latitude);
      minLng = math.min(minLng, p.longitude);
      maxLng = math.max(maxLng, p.longitude);
    }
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
    return FlutterMap(
      options: MapOptions(
        initialCameraFit: CameraFit.bounds(
          bounds: _bounds(),
          padding: const EdgeInsets.all(18),
        ),
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.none,
        ),
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.endurance.ai',
        ),
        PolylineLayer(
          polylines: [
            Polyline(points: points, strokeWidth: 3.5, color: lineColor),
          ],
        ),
      ],
    );
  }
}

class _EmptyFeedState extends StatelessWidget {
  final bool hasAnyData;
  final VoidCallback onOpenProfile;

  const _EmptyFeedState({
    required this.hasAnyData,
    required this.onOpenProfile,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.directions_run, size: 56, color: Color(0xFFFC5200)),
            const SizedBox(height: 14),
            Text(
              hasAnyData ? '此分類目前沒有運動紀錄' : '尚未有同步的運動紀錄',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              hasAnyData
                  ? '請切換其他運動類型篩選，或重新同步 Strava。'
                  : '請前往「我（個人設定）」透過 Strava 授權、網頁 Cookie 同步，或匯入離線 activities.csv。',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[700], height: 1.5),
            ),
            if (!hasAnyData) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onOpenProfile,
                icon: const Icon(Icons.settings),
                label: const Text('前往個人設定同步資料'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:endurance_ai_flutter/models/activity_record.dart';
import 'package:endurance_ai_flutter/services/strava_service.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  List<ActivityRecord> _activities = [];
  bool _loading = true;
  bool _syncing = false;
  int _selectedDays = 30; // 30: 1個月, 180: 半年, 365: 1年

  @override
  void initState() {
    super.initState();
    _loadCache();
  }

  Future<void> _loadCache() async {
    final list = await StravaService.loadCachedActivities();
    if (!mounted) return;
    setState(() {
      _activities = list;
      _loading = false;
    });
  }

  Future<void> _handleSync([int? overrideDays]) async {
    if (_syncing) return;
    final targetDays = overrideDays ?? _selectedDays;
    setState(() {
      _selectedDays = targetDays;
      _syncing = true;
    });
    try {
      final msg = await StravaService.syncActivities(days: targetDays);
      await _loadCache();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          duration: const Duration(seconds: 4),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _syncing = false);
      }
    }
  }

  void _showActivityDetail(ActivityRecord initial) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            var current = initial;
            if (current.avgHr.isEmpty && current.gearName.isEmpty) {
              StravaService.enrichActivityDetail(current).then((enriched) {
                if (ctx.mounted) {
                  setModalState(() => initial = enriched);
                  _loadCache();
                }
              });
            }
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        current.isRide ? Icons.directions_bike : Icons.directions_run,
                        color: current.isRide ? Colors.lightBlue : Colors.deepOrange,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          current.name,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(current.date, style: TextStyle(color: Colors.grey.shade600)),
                    ],
                  ),
                  const Divider(height: 24),
                  Wrap(
                    spacing: 20,
                    runSpacing: 12,
                    children: [
                      _detailChip('距離', '${current.distKm.toStringAsFixed(2)} km'),
                      _detailChip('時間', '${current.timeMin.round()} 分'),
                      _detailChip(current.isRide ? '均速' : '配速', current.paceOrSpeed),
                      if (current.elevGain.isNotEmpty) _detailChip('爬升', current.elevGain),
                      if (current.avgHr.isNotEmpty) _detailChip('平均心率', current.avgHr),
                      if (current.maxHr.isNotEmpty) _detailChip('最大心率', current.maxHr),
                      if (current.cadence.isNotEmpty) _detailChip('步頻/踏頻', current.cadence),
                      if (current.gearName.isNotEmpty) _detailChip('裝備', current.gearName),
                      if (current.deviceName.isNotEmpty) _detailChip('裝置', current.deviceName),
                    ],
                  ),
                  if (current.description.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(current.description, style: TextStyle(color: Colors.grey.shade700)),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _detailChip(String label, String value) {
    return SizedBox(
      width: 105,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildRangeChip(String label, int days) {
    final selected = _selectedDays == days;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: selected ? FontWeight.bold : FontWeight.w500,
          color: selected ? Colors.deepOrange : Colors.black87,
        ),
      ),
      selected: selected,
      selectedColor: Colors.deepOrange.withValues(alpha: 0.14),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      onSelected: _syncing
          ? null
          : (_) {
              setState(() => _selectedDays = days);
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('運動動態', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '已快取 ${_activities.length} 筆運動紀錄',
                      style: TextStyle(fontSize: 13.5, color: Colors.grey.shade700),
                    ),
                    TextButton.icon(
                      onPressed: _syncing ? null : () => _handleSync(),
                      icon: _syncing
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync, size: 18, color: Colors.deepOrange),
                      label: Text(
                        _syncing ? '同步中...' : '同步 Strava',
                        style: const TextStyle(
                          color: Colors.deepOrange,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Text('更新範圍：', style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700)),
                    const SizedBox(width: 4),
                    _buildRangeChip('1個月', 30),
                    const SizedBox(width: 6),
                    _buildRangeChip('半年', 180),
                    const SizedBox(width: 6),
                    _buildRangeChip('1年', 365),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _activities.isEmpty
                    ? Center(
                        child: Text(
                          '尚無運動紀錄，請選擇範圍並點擊「同步 Strava」',
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _handleSync(),
                        child: ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: _activities.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (ctx, i) {
                            final a = _activities[i];
                            return Card(
                              elevation: 0,
                              color: Colors.grey.shade100,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => _showActivityDetail(a),
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            a.isRide ? Icons.directions_bike : Icons.directions_run,
                                            color: a.isRide ? Colors.lightBlue : Colors.deepOrange,
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              a.name,
                                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          Text(
                                            a.date,
                                            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          _metricCol('距離', '${a.distKm.toStringAsFixed(2)} km'),
                                          _metricCol(a.isRide ? '均速' : '配速', a.paceOrSpeed),
                                          _metricCol('時間', '${a.timeMin.round()} 分'),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _metricCol(String label, String val) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        const SizedBox(height: 2),
        Text(val, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }
}
import 'dart:math' as math;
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
  int _selectedDays = 30;
  final Set<int> _enrichingIds = {};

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
    _bgEnrichMissingMaps(list);
  }

  Future<void> _bgEnrichMissingMaps(List<ActivityRecord> list) async {
    int count = 0;
    for (final a in list) {
      if (!mounted || count >= 12) break;
      if ((a.latLngPoints.isEmpty || a.avgHr.isEmpty) && !_enrichingIds.contains(a.id)) {
        _enrichingIds.add(a.id);
        count++;
        final updated = await StravaService.enrichActivityDetail(a);
        if (!mounted) return;
        if (updated.latLngPoints.isNotEmpty || updated.avgHr.isNotEmpty) {
          final idx = _activities.indexWhere((e) => e.id == a.id);
          if (idx != -1) {
            setState(() {
              _activities[idx] = updated;
            });
          }
        }
      }
    }
  }

  Future<void> _handleSync() async {
    if (_syncing) return;
    setState(() => _syncing = true);
    try {
      final msg = await StravaService.syncActivities(days: _selectedDays);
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

  String _formatDuration(double timeMin) {
    final totalMin = timeMin.round();
    if (totalMin < 60) return '$totalMin 分';
    final h = totalMin ~/ 60;
    final m = totalMin % 60;
    return '$h小時 ${m.toString().padLeft(2, '0')}分';
  }

  Future<void> _openActivityDetail(ActivityRecord record) async {
    final updated = await Navigator.of(context).push<ActivityRecord>(
      MaterialPageRoute(
        builder: (_) => ActivityDetailScreen(record: record),
      ),
    );
    if (updated != null && mounted) {
      final idx = _activities.indexWhere((e) => e.id == updated.id);
      if (idx != -1) {
        setState(() {
          _activities[idx] = updated;
        });
      }
    }
  }

  Widget _buildSegmentedRange() {
    const options = [
      (label: '1個月', days: 30),
      (label: '半年', days: 180),
      (label: '1年', days: 365),
    ];
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((opt) {
          final active = _selectedDays == opt.days;
          return GestureDetector(
            onTap: _syncing ? null : () => setState(() => _selectedDays = opt.days),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: active ? Colors.white : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                boxShadow: active
                    ? const [
                        BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 2,
                          offset: Offset(0, 1),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                opt.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.bold : FontWeight.w500,
                  color: active ? const Color(0xFFFC4C02) : Colors.grey.shade700,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F3F5),
      body: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: StravaService.buildBackgroundBridge(),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '${_activities.length} 筆紀錄',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const Spacer(),
                      _buildSegmentedRange(),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 30,
                        child: FilledButton.tonalIcon(
                          onPressed: _syncing ? null : _handleSync,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0x1FFC4C02),
                            foregroundColor: const Color(0xFFFC4C02),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          icon: const Icon(Icons.sync, size: 15),
                          label: Text(
                            _syncing ? '同步中' : '同步',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_syncing)
                  const LinearProgressIndicator(
                    minHeight: 2,
                    color: Color(0xFFFC4C02),
                    backgroundColor: Colors.transparent,
                  ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _activities.isEmpty
                          ? Center(
                              child: Text(
                                '尚無運動紀錄，請先至「我」登入 Strava 並點擊「同步」',
                                style: TextStyle(color: Colors.grey.shade600),
                              ),
                            )
                          : RefreshIndicator(
                              color: const Color(0xFFFC4C02),
                              onRefresh: _handleSync,
                              child: ListView.separated(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                itemCount: _activities.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 8),
                                itemBuilder: (ctx, i) => _buildStravaCard(_activities[i]),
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

  Widget _buildStravaCard(ActivityRecord a) {
    final accentColor = a.isRide ? const Color(0xFF0288D1) : const Color(0xFFFC4C02);
    final subtitleParts = <String>[
      a.date,
      if (a.deviceName.isNotEmpty) a.deviceName,
    ];

    return Material(
      color: Colors.white,
      child: InkWell(
        onTap: () => _openActivityDetail(a),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: const Color(0x1FFC4C02),
                    child: Icon(
                      a.isRide ? Icons.directions_bike : Icons.directions_run,
                      size: 18,
                      color: accentColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '草港.芋 芋.學友',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subtitleParts.join(' · '),
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 20, color: Colors.grey.shade400),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    a.isRide ? Icons.pedal_bike : Icons.directions_run,
                    size: 20,
                    color: Colors.black87,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      a.name,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _statColumn('距離', '${a.distKm.toStringAsFixed(2)} 公里'),
                  ),
                  Expanded(
                    child: _statColumn(a.isRide ? '均速' : '配速', a.paceOrSpeed),
                  ),
                  Expanded(
                    child: _statColumn('時間', _formatDuration(a.timeMin)),
                  ),
                ],
              ),
              if (a.avgHr.isNotEmpty || a.elevGain.isNotEmpty || a.cadence.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    if (a.avgHr.isNotEmpty)
                      _miniBadge(Icons.favorite, '均心 ${a.avgHr}', Colors.redAccent),
                    if (a.elevGain.isNotEmpty)
                      _miniBadge(Icons.terrain, '爬升 ${a.elevGain}', Colors.teal),
                    if (a.cadence.isNotEmpty)
                      _miniBadge(Icons.speed, a.cadence, Colors.indigo),
                  ],
                ),
              ],
              if (a.description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  a.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
                ),
              ],
              if (a.latLngPoints.length >= 2) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    height: 165,
                    width: double.infinity,
                    child: RouteMapPreview(
                      points: a.latLngPoints,
                      strokeColor: accentColor,
                      showLabels: false,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _statColumn(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: Colors.black87),
        ),
      ],
    );
  }

  Widget _miniBadge(IconData icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(fontSize: 12, color: Colors.grey.shade700, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

class ActivityDetailScreen extends StatefulWidget {
  final ActivityRecord record;
  const ActivityDetailScreen({super.key, required this.record});

  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> {
  late ActivityRecord _record;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _record = widget.record;
    if (_record.latLngPoints.isEmpty || _record.avgHr.isEmpty || _record.cadence.isEmpty) {
      _refreshDetail();
    }
  }

  Future<void> _refreshDetail() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final updated = await StravaService.enrichActivityDetail(_record);
    if (!mounted) return;
    setState(() {
      _record = updated;
      _refreshing = false;
    });
  }

  String _formatFullDuration(double timeMin) {
    final totalSec = (timeMin * 60).round();
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final accentColor = _record.isRide ? const Color(0xFF0288D1) : const Color(0xFFFC4C02);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.of(context).pop(_record);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F3F5),
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(_record),
          ),
          title: Text(
            _record.isRide ? '單車訓練詳情' : '跑步訓練詳情',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              tooltip: '重新抓取 Strava 完整數據',
              onPressed: _refreshing ? null : _refreshDetail,
              icon: _refreshing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_record.latLngPoints.length >= 2)
                Container(
                  color: Colors.white,
                  child: Column(
                    children: [
                      SizedBox(
                        height: 260,
                        width: double.infinity,
                        child: InteractiveViewer(
                          minScale: 1.0,
                          maxScale: 4.5,
                          child: RouteMapPreview(
                            points: _record.latLngPoints,
                            strokeColor: accentColor,
                            showLabels: true,
                          ),
                        ),
                      ),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        color: Colors.grey.shade100,
                        child: Text(
                          '雙指或滾輪可縮放檢視路線軌跡（共 ${_record.latLngPoints.length} 個取樣座標點）',
                          style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                        ),
                      ),
                    ],
                  ),
                ),

              Container(
                width: double.infinity,
                color: Colors.white,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: const Color(0x1FFC4C02),
                          child: Icon(
                            _record.isRide ? Icons.directions_bike : Icons.directions_run,
                            color: accentColor,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '草港.芋 芋.學友',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '${_record.date}${_record.deviceName.isNotEmpty ? " · ${_record.deviceName}" : ""}',
                              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _record.name,
                      style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
                    ),
                    if (_record.description.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        _record.description,
                        style: TextStyle(fontSize: 14, color: Colors.grey.shade800, height: 1.4),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),

              Container(
                width: double.infinity,
                color: Colors.white,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '核心數據分析',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _detailMetricBox(
                            '總距離',
                            '${_record.distKm.toStringAsFixed(2)} km',
                            Icons.straighten,
                            accentColor,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _detailMetricBox(
                            '移動時間',
                            _formatFullDuration(_record.timeMin),
                            Icons.timer_outlined,
                            Colors.blueGrey,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _detailMetricBox(
                            _record.isRide ? '平均時速' : '平均配速',
                            _record.paceOrSpeed,
                            Icons.speed,
                            Colors.deepOrange,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _detailMetricBox(
                            '總爬升高度',
                            _record.elevGain.isNotEmpty ? _record.elevGain : '--',
                            Icons.terrain,
                            Colors.teal,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _detailMetricBox(
                            '平均心率',
                            _record.avgHr.isNotEmpty ? _record.avgHr : '--',
                            Icons.favorite_border,
                            Colors.redAccent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _detailMetricBox(
                            '最大心率',
                            _record.maxHr.isNotEmpty ? _record.maxHr : '--',
                            Icons.favorite,
                            Colors.red.shade700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _detailMetricBox(
                            _record.isRide ? '平均踏頻' : '平均步頻',
                            _record.cadence.isNotEmpty ? _record.cadence : '--',
                            Icons.directions_walk,
                            Colors.indigo,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _detailMetricBox(
                            '消耗熱量',
                            _record.calories.isNotEmpty ? _record.calories : '--',
                            Icons.local_fire_department,
                            Colors.orange.shade700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (_record.hrSeries.length >= 2) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  color: Colors.white,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '心率變化曲線',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '${_record.avgHr} / 最大 ${_record.maxHr}',
                            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 120,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: _HrChartPainter(_record.hrSeries),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),

              Container(
                width: double.infinity,
                color: Colors.white,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '裝備與裝置紀錄',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 10),
                    _infoRow(
                      Icons.watch,
                      '紀錄裝置',
                      _record.deviceName.isNotEmpty ? _record.deviceName : '未提供裝置名稱',
                    ),
                    const Divider(height: 20),
                    _infoRow(
                      _record.isRide ? Icons.pedal_bike : Icons.hiking,
                      '使用裝備',
                      _record.gearName.isNotEmpty ? _record.gearName : '未指定鞋款或車款',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailMetricBox(String label, String value, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F7F9),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String title, String value) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Colors.grey.shade700),
        const SizedBox(width: 12),
        Text(title, style: TextStyle(fontSize: 13.5, color: Colors.grey.shade600)),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _HrChartPainter extends CustomPainter {
  final List<int> series;
  _HrChartPainter(this.series);

  @override
  void paint(Canvas canvas, Size size) {
    if (series.length < 2) return;
    final minVal = series.reduce(math.min).toDouble() - 5;
    final maxVal = series.reduce(math.max).toDouble() + 5;
    final span = math.max(maxVal - minVal, 10.0);

    final gridPaint = Paint()
      ..color = Colors.grey.shade200
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, size.height * 0.25), Offset(size.width, size.height * 0.25), gridPaint);
    canvas.drawLine(Offset(0, size.height * 0.5), Offset(size.width, size.height * 0.5), gridPaint);
    canvas.drawLine(Offset(0, size.height * 0.75), Offset(size.width, size.height * 0.75), gridPaint);

    final path = Path();
    final fillPath = Path();
    for (int i = 0; i < series.length; i++) {
      final x = (i / (series.length - 1)) * size.width;
      final norm = (series[i] - minVal) / span;
      final y = size.height - (norm * (size.height - 16) + 8);
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    canvas.drawPath(
      fillPath,
      Paint()..color = Colors.redAccent.withValues(alpha: 0.14),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.redAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _HrChartPainter oldDelegate) => oldDelegate.series != series;
}

class RouteMapPreview extends StatelessWidget {
  final List<List<double>> points;
  final Color strokeColor;
  final bool showLabels;

  const RouteMapPreview({
    super.key,
    required this.points,
    this.strokeColor = const Color(0xFFFC4C02),
    this.showLabels = false,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RouteMapPainter(
        points: points,
        strokeColor: strokeColor,
        showLabels: showLabels,
      ),
    );
  }
}

class _RouteMapPainter extends CustomPainter {
  final List<List<double>> points;
  final Color strokeColor;
  final bool showLabels;

  _RouteMapPainter({
    required this.points,
    required this.strokeColor,
    required this.showLabels,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = const Color(0xFFECEAE2);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final gridPaint = Paint()
      ..color = const Color(0xFFDFDDD3)
      ..strokeWidth = 1.0;
    const step = 28.0;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (points.length < 2) return;

    double minLat = points.first[0], maxLat = points.first[0];
    double minLng = points.first[1], maxLng = points.first[1];
    for (final p in points) {
      if (p[0] < minLat) minLat = p[0];
      if (p[0] > maxLat) maxLat = p[0];
      if (p[1] < minLng) minLng = p[1];
      if (p[1] > maxLng) maxLng = p[1];
    }

    final midLatRad = ((minLat + maxLat) / 2.0) * math.pi / 180.0;
    final lngScale = math.cos(midLatRad).abs().clamp(0.2, 1.0);

    final latSpan = math.max(maxLat - minLat, 0.0005);
    final lngSpan = math.max((maxLng - minLng) * lngScale, 0.0005);

    const pad = 22.0;
    final drawW = math.max(size.width - pad * 2, 10.0);
    final drawH = math.max(size.height - pad * 2, 10.0);
    final scale = math.min(drawW / lngSpan, drawH / latSpan);

    final routeW = lngSpan * scale;
    final routeH = latSpan * scale;
    final offsetX = (size.width - routeW) / 2.0;
    final offsetY = (size.height - routeH) / 2.0;

    Offset toCanvas(List<double> pt) {
      final x = offsetX + ((pt[1] - minLng) * lngScale) * scale;
      final y = offsetY + (maxLat - pt[0]) * scale;
      return Offset(x, y);
    }

    final path = Path();
    final firstOffset = toCanvas(points.first);
    path.moveTo(firstOffset.dx, firstOffset.dy);
    for (int i = 1; i < points.length; i++) {
      final o = toCanvas(points[i]);
      path.lineTo(o.dx, o.dy);
    }

    final casingPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, casingPaint);

    final routePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, routePaint);

    final startPt = firstOffset;
    final endPt = toCanvas(points.last);

    canvas.drawCircle(startPt, 5.5, Paint()..color = Colors.white);
    canvas.drawCircle(startPt, 4.0, Paint()..color = const Color(0xFF2E7D32));

    canvas.drawCircle(endPt, 5.5, Paint()..color = Colors.white);
    canvas.drawCircle(endPt, 4.0, Paint()..color = const Color(0xFF212121));

    if (showLabels) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${minLat.toStringAsFixed(4)}, ${minLng.toStringAsFixed(4)}',
          style: const TextStyle(fontSize: 10, color: Color(0xFF6E6D66)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(10, size.height - tp.height - 6));
    }
  }

  @override
  bool shouldRepaint(covariant _RouteMapPainter oldDelegate) {
    return oldDelegate.points != points || oldDelegate.strokeColor != strokeColor;
  }
}
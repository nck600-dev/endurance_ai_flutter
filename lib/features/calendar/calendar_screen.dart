import 'package:flutter/material.dart';
import 'package:endurance_ai_flutter/models/activity_record.dart';
import 'package:endurance_ai_flutter/services/strava_service.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  List<ActivityRecord> _activities = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant CalendarScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadData();
  }

  Future<void> _loadData() async {
    final list = await StravaService.loadCachedActivities();
    if (!mounted) return;
    setState(() {
      _activities = list;
      _loading = false;
    });
  }

  void _changeMonth(int delta) {
    setState(() {
      _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month + delta, 1);
    });
    _loadData();
  }

  String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _showDayDetail(DateTime day, List<ActivityRecord> dayActs) {
    if (dayActs.isEmpty) return;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${day.year} 年 ${day.month} 月 ${day.day} 日 訓練明細',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            ...dayActs.map((a) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    a.isRide ? Icons.directions_bike : Icons.directions_run,
                    color: a.isRide ? Colors.lightBlue : Colors.deepOrange,
                  ),
                  title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${a.distKm.toStringAsFixed(1)} km · ${a.timeMin.round()} 分 · ${a.paceOrSpeed}${a.avgHr.isNotEmpty ? " · ${a.avgHr}" : ""}',
                  ),
                )),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final year = _focusedMonth.year;
    final month = _focusedMonth.month;
    final firstDay = DateTime(year, month, 1);
    final lastDay = DateTime(year, month + 1, 0);

    final byDate = <String, List<ActivityRecord>>{};
    double monthRunKm = 0.0;
    double monthRideKm = 0.0;

    for (final a in _activities) {
      byDate.putIfAbsent(a.date, () => []).add(a);
      if (a.date.startsWith('$year-${month.toString().padLeft(2, '0')}-')) {
        if (a.isRide) {
          monthRideKm += a.distKm;
        } else if (a.isRun) {
          monthRunKm += a.distKm;
        }
      }
    }

    final startOffset = firstDay.weekday - 1;
    final totalCells = startOffset + lastDay.day;
    final weekCount = (totalCells / 7).ceil();
    final now = DateTime.now();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 24),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                      child: Row(
                        children: [
                          const SizedBox(width: 32),
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.chevron_left),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _changeMonth(-1),
                                ),
                                Text(
                                  '$year 年 $month 月 訓練月報表',
                                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.chevron_right),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _changeMonth(1),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 32,
                            child: IconButton(
                              tooltip: '重新整理',
                              padding: EdgeInsets.zero,
                              icon: Icon(Icons.refresh, size: 20, color: Colors.grey.shade700),
                              onPressed: _loadData,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade200,
                        border: Border(
                          top: BorderSide(color: Colors.grey.shade300),
                          bottom: BorderSide(color: Colors.grey.shade300),
                        ),
                      ),
                      child: Row(
                        children: [
                          ...['一', '二', '三', '四', '五', '六', '日'].map(
                            (d) => Expanded(
                              flex: 10,
                              child: Center(
                                child: Text(
                                  d,
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                ),
                              ),
                            ),
                          ),
                          const Expanded(
                            flex: 13,
                            child: Center(
                              child: Text(
                                '週記',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Colors.deepOrange,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ...List.generate(weekCount, (w) {
                      double weekRunKm = 0.0;
                      double weekRideKm = 0.0;

                      final dayWidgets = List.generate(7, (dow) {
                        final dayNum = w * 7 + dow - startOffset + 1;
                        if (dayNum < 1 || dayNum > lastDay.day) {
                          return const Expanded(flex: 10, child: SizedBox(height: 62));
                        }

                        final dayDate = DateTime(year, month, dayNum);
                        final acts = byDate[_dateKey(dayDate)] ?? [];
                        double dayRunKm = 0.0;
                        double dayRideKm = 0.0;
                        for (final a in acts) {
                          if (a.isRide) {
                            dayRideKm += a.distKm;
                          } else if (a.isRun) {
                            dayRunKm += a.distKm;
                          }
                        }
                        weekRunKm += dayRunKm;
                        weekRideKm += dayRideKm;

                        final isToday = now.year == dayDate.year &&
                            now.month == dayDate.month &&
                            now.day == dayDate.day;

                        return Expanded(
                          flex: 10,
                          child: InkWell(
                            onTap: acts.isEmpty ? null : () => _showDayDetail(dayDate, acts),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 62),
                              padding: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 5),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '$dayNum',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: isToday ? FontWeight.bold : FontWeight.w600,
                                      color: isToday ? Colors.deepOrange : Colors.black87,
                                    ),
                                  ),
                                  if (dayRunKm > 0) ...[
                                    const SizedBox(height: 2),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.directions_run, size: 11, color: Colors.deepOrange),
                                          const SizedBox(width: 1),
                                          Text(
                                            '${dayRunKm.toStringAsFixed(1)}k',
                                            style: const TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.black87,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (dayRideKm > 0) ...[
                                    const SizedBox(height: 1.5),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.directions_bike, size: 11, color: Colors.lightBlue),
                                          const SizedBox(width: 1),
                                          Text(
                                            '${dayRideKm.toStringAsFixed(1)}k',
                                            style: const TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.black87,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      });

                      return Container(
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
                        ),
                        child: Row(
                          children: [
                            ...dayWidgets,
                            Expanded(
                              flex: 13,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (weekRunKm > 0)
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.directions_run, size: 12, color: Colors.deepOrange),
                                            const SizedBox(width: 2),
                                            Text(
                                              '${weekRunKm.toStringAsFixed(1)}k',
                                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
                                            ),
                                          ],
                                        ),
                                      ),
                                    if (weekRunKm > 0 && weekRideKm > 0) const SizedBox(height: 2),
                                    if (weekRideKm > 0)
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.directions_bike, size: 12, color: Colors.lightBlue),
                                            const SizedBox(width: 2),
                                            Text(
                                              '${weekRideKm.toStringAsFixed(1)}k',
                                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                const Icon(Icons.directions_run, size: 28, color: Colors.deepOrange),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('本月跑步總計', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                                    Text(
                                      '${monthRunKm.toStringAsFixed(1)} km',
                                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                const Icon(Icons.directions_bike, size: 28, color: Colors.lightBlue),
                                const SizedBox(width: 10),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('本月單車總計', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                                    Text(
                                      '${monthRideKm.toStringAsFixed(1)} km',
                                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              ],
                            ),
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
}
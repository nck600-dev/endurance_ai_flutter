import 'package:flutter/material.dart';
import '../../models/activity_record.dart';
import '../../services/strava_service.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month, 1);
  List<ActivityRecord> _allActivities = [];
  String? _selectedDate;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await StravaService.loadCachedActivities();
    if (mounted) setState(() => _allActivities = list);
  }

  @override
  Widget build(BuildContext context) {
    final year = _focusedMonth.year;
    final month = _focusedMonth.month;
    final prefix = '$year-${month.toString().padLeft(2, '0')}';

    // 精準篩選當月全部快取紀錄並加總
    final monthRecords = _allActivities.where((a) => a.date.startsWith(prefix)).toList();
    double totalRunKm = 0.0;
    double totalRideKm = 0.0;
    for (final r in monthRecords) {
      if (r.isRun) {
        totalRunKm += r.distKm;
      } else if (r.isRide) {
        totalRideKm += r.distKm;
      }
    }

    // 建構 Mon~Sun 週列
    final firstDay = DateTime(year, month, 1);
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final leadingEmpty = (firstDay.weekday - 1) % 7; // Mon=0 .. Sun=6
    final cells = <DateTime?>[
      ...List<DateTime?>.filled(leadingEmpty, null),
      ...List.generate(daysInMonth, (i) => DateTime(year, month, i + 1)),
    ];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final weekCount = cells.length ~/ 7;

    final selectedRecords = _selectedDate == null
        ? <ActivityRecord>[]
        : monthRecords.where((a) => a.date == _selectedDate).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(10),
        children: [
          // 月份切換列
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() {
                  _focusedMonth = DateTime(year, month - 1, 1);
                  _selectedDate = null;
                }),
              ),
              Text('$year 年 $month 月 訓練月報表', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() {
                  _focusedMonth = DateTime(year, month + 1, 1);
                  _selectedDate = null;
                }),
              ),
            ],
          ),
          // 星期標頭 + 週記
          Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            color: Colors.white,
            child: Row(
              children: [
                ...['一', '二', '三', '四', '五', '六', '日'].map(
                  (d) => Expanded(
                    child: Center(
                      child: Text(d, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                    ),
                  ),
                ),
                const SizedBox(
                  width: 68,
                  child: Center(
                    child: Text('週記', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Color(0xFFFC5200))),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // 每一週列
          ...List.generate(weekCount, (w) {
            final weekDays = cells.sublist(w * 7, w * 7 + 7);
            double weekRun = 0.0;
            double weekRide = 0.0;

            for (final d in weekDays) {
              if (d == null) continue;
              final dStr = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
              for (final r in monthRecords.where((a) => a.date == dStr)) {
                if (r.isRun) weekRun += r.distKm;
                if (r.isRide) weekRide += r.distKm;
              }
            }

            return Container(
              height: 58,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
              ),
              child: Row(
                children: [
                  ...weekDays.map((d) {
                    if (d == null) return const Expanded(child: SizedBox());
                    final dStr = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                    final dayRecs = monthRecords.where((a) => a.date == dStr).toList();
                    final hasRun = dayRecs.any((r) => r.isRun);
                    final hasRide = dayRecs.any((r) => r.isRide);
                    final isSel = _selectedDate == dStr;

                    return Expanded(
                      child: InkWell(
                        onTap: dayRecs.isEmpty ? null : () => setState(() => _selectedDate = dStr),
                        child: Container(
                          color: isSel ? const Color(0xFFFC5200).withValues(alpha: 0.15) : null,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('${d.day}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 3),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (hasRun) const Icon(Icons.directions_run, size: 13, color: Color(0xFFFC5200)),
                                  if (hasRide) const Icon(Icons.directions_bike, size: 13, color: Color(0xFF0284C7)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  // 右側週記（純向量圖示 + 公里數）
                  Container(
                    width: 68,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    color: const Color(0xFFF9FAFB),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.directions_run, size: 12, color: Color(0xFFFC5200)),
                            const SizedBox(width: 2),
                            Expanded(
                              child: Text(
                                '${weekRun.toStringAsFixed(1)}k',
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Icon(Icons.directions_bike, size: 12, color: Color(0xFF0284C7)),
                            const SizedBox(width: 2),
                            Expanded(
                              child: Text(
                                '${weekRide.toStringAsFixed(1)}k',
                                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 12),
          // 底部本月精準總計卡片
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.directions_run, color: Color(0xFFFC5200), size: 22),
                      const SizedBox(width: 6),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('本月跑步總計', style: TextStyle(fontSize: 12, color: Colors.grey)),
                          Text('${totalRunKm.toStringAsFixed(1)} km', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                        ],
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const Icon(Icons.directions_bike, color: Color(0xFF0284C7), size: 22),
                      const SizedBox(width: 6),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('本月單車總計', style: TextStyle(fontSize: 12, color: Colors.grey)),
                          Text('${totalRideKm.toStringAsFixed(1)} km', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (selectedRecords.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('$_selectedDate 訓練明細', style: const TextStyle(fontWeight: FontWeight.bold)),
            ...selectedRecords.map(
              (r) => Card(
                color: Colors.white,
                child: ListTile(
                  leading: Icon(r.isRide ? Icons.directions_bike : Icons.directions_run, color: const Color(0xFFFC5200)),
                  title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text('${r.distKm} km · ${r.timeMin.round()} 分 · ${r.paceOrSpeed}'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
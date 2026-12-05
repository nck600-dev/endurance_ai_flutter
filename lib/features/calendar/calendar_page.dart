import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/activity_record.dart';
import '../feed/activity_detail_page.dart';

/// 月報表分頁：Mon～Sun 週曆、單日運動圖示、右側「週記」圖示統計與底部月總計。
class CalendarPage extends StatefulWidget {
  final List<ActivityRecord> activities;
  final ValueChanged<List<ActivityRecord>> onActivitiesChanged;

  const CalendarPage({
    super.key,
    required this.activities,
    required this.onActivitiesChanged,
  });

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _displayMonth;
  DateTime? _selectedDate;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _displayMonth = DateTime(now.year, now.month, 1);
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  void _shiftMonth(int offset) {
    setState(() {
      _displayMonth = DateTime(
        _displayMonth.year,
        _displayMonth.month + offset,
        1,
      );
      _selectedDate = null;
    });
  }

  String _dayKey(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  Map<String, List<ActivityRecord>> _groupByDay() {
    final map = <String, List<ActivityRecord>>{};
    for (final a in widget.activities) {
      final key = _dayKey(a.date);
      map.putIfAbsent(key, () => []).add(a);
    }
    return map;
  }

  List<List<DateTime>> _buildWeeksForMonth(DateTime monthFirst) {
    final offsetToMonday = monthFirst.weekday - DateTime.monday;
    final gridStart = monthFirst.subtract(Duration(days: offsetToMonday));

    final nextMonth = DateTime(monthFirst.year, monthFirst.month + 1, 1);
    final monthLast = nextMonth.subtract(const Duration(days: 1));
    final offsetToSunday = DateTime.sunday - monthLast.weekday;
    final gridEnd = monthLast.add(Duration(days: offsetToSunday));

    final weeks = <List<DateTime>>[];
    var cursor = gridStart;
    while (!cursor.isAfter(gridEnd)) {
      final week = List.generate(
        7,
        (i) => DateTime(cursor.year, cursor.month, cursor.day + i),
      );
      weeks.add(week);
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 7);
    }
    return weeks;
  }

  @override
  Widget build(BuildContext context) {
    final byDay = _groupByDay();
    final weeks = _buildWeeksForMonth(_displayMonth);

    final monthRecords = widget.activities
        .where(
          (a) =>
              a.date.year == _displayMonth.year &&
              a.date.month == _displayMonth.month,
        )
        .toList();
    final monthRunRecords = monthRecords.where((a) => a.isRun).toList();
    final monthRideRecords = monthRecords.where((a) => a.isRide).toList();

    final monthRunKm = monthRunRecords.fold<double>(
      0,
      (sum, a) => sum + a.distanceKm,
    );
    final monthRideKm = monthRideRecords.fold<double>(
      0,
      (sum, a) => sum + a.distanceKm,
    );
    final monthTotalKm = monthRecords.fold<double>(
      0,
      (sum, a) => sum + a.distanceKm,
    );
    final monthTotalSeconds = monthRecords.fold<int>(
      0,
      (sum, a) => sum + a.movingTimeSeconds,
    );

    final selectedRecords = _selectedDate == null
        ? const <ActivityRecord>[]
        : (byDay[_dayKey(_selectedDate!)] ?? const <ActivityRecord>[]);

    return Scaffold(
      appBar: AppBar(
        title: const Text('月報表日曆'),
        actions: [
          TextButton(
            onPressed: () {
              final now = DateTime.now();
              setState(() {
                _displayMonth = DateTime(now.year, now.month, 1);
                _selectedDate = DateTime(now.year, now.month, now.day);
              });
            },
            child: const Text('本月'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  DateFormat('yyyy 年 M 月').format(_displayMonth),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          // 星期標題列（Mon ~ Sun + 週記）
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            color: const Color(0xFFF7F7FA),
            child: const Row(
              children: [
                _HeaderCell('一'),
                _HeaderCell('二'),
                _HeaderCell('三'),
                _HeaderCell('四'),
                _HeaderCell('五'),
                _HeaderCell('六'),
                _HeaderCell('日'),
                _HeaderCell('週記', flex: 2, highlight: true),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
              children: [
                ...weeks.map((weekDays) {
                  double weekRunKm = 0;
                  double weekRideKm = 0;
                  for (final d in weekDays) {
                    for (final rec
                        in byDay[_dayKey(d)] ?? const <ActivityRecord>[]) {
                      if (rec.isRun) weekRunKm += rec.distanceKm;
                      if (rec.isRide) weekRideKm += rec.distanceKm;
                    }
                  }

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ...weekDays.map((day) {
                            final inMonth = day.month == _displayMonth.month;
                            final dayRecords = byDay[_dayKey(day)] ??
                                const <ActivityRecord>[];
                            final dayKm = dayRecords.fold<double>(
                              0,
                              (sum, e) => sum + e.distanceKm,
                            );
                            final isSelected = _selectedDate != null &&
                                _dayKey(_selectedDate!) == _dayKey(day);
                            final hasRun = dayRecords.any((e) => e.isRun);
                            final hasRide = dayRecords.any((e) => e.isRide);

                            return Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setState(() => _selectedDate = day);
                                },
                                child: Container(
                                  margin: const EdgeInsets.all(2),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 5,
                                    horizontal: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(0xFFFC5200)
                                            .withValues(alpha: 0.14)
                                        : (dayRecords.isNotEmpty
                                            ? Colors.white
                                            : Colors.transparent),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSelected
                                          ? const Color(0xFFFC5200)
                                          : (dayRecords.isNotEmpty
                                              ? Colors.grey.shade200
                                              : Colors.transparent),
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '${day.day}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: dayRecords.isNotEmpty
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          color: inMonth
                                              ? Colors.black87
                                              : Colors.grey.shade400,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      if (dayRecords.isNotEmpty) ...[
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            if (hasRun)
                                              const Icon(
                                                Icons.directions_run,
                                                size: 13,
                                                color: Color(0xFFFC5200),
                                              ),
                                            if (hasRide)
                                              const Icon(
                                                Icons.directions_bike,
                                                size: 13,
                                                color: Color(0xFF0284C7),
                                              ),
                                            if (!hasRun && !hasRide)
                                              const Icon(
                                                Icons.fitness_center,
                                                size: 13,
                                                color: Color(0xFF16A34A),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          dayKm.toStringAsFixed(1),
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                          maxLines: 1,
                                        ),
                                      ] else
                                        const SizedBox(height: 24),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }),
                          // 最右側「週記」欄位（圖示 + 公里數）
                          Expanded(
                            flex: 2,
                            child: Container(
                              margin: const EdgeInsets.all(2),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF5EF),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: const Color(0xFFFFDEC9),
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.directions_run,
                                        size: 13,
                                        color: Color(0xFFFC5200),
                                      ),
                                      const SizedBox(width: 3),
                                      Expanded(
                                        child: Text(
                                          weekRunKm.toStringAsFixed(1),
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFFC5200),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.directions_bike,
                                        size: 13,
                                        color: Color(0xFF0284C7),
                                      ),
                                      const SizedBox(width: 3),
                                      Expanded(
                                        child: Text(
                                          weekRideKm.toStringAsFixed(1),
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF0284C7),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 10),
                if (_selectedDate != null)
                  _SelectedDayDetails(
                    selectedDate: _selectedDate!,
                    records: selectedRecords,
                    onTapRecord: (rec) {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ActivityDetailPage(
                            activity: rec,
                            onActivityUpdated: (updated) {
                              final next = widget.activities
                                  .map((e) => e.id == updated.id ? updated : e)
                                  .toList();
                              widget.onActivitiesChanged(next);
                            },
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          // 底部當月總計欄
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
            ),
            child: Row(
              children: [
                _MonthSummaryTile(
                  label: '當月總計 (${monthRecords.length}筆)',
                  value: '${monthTotalKm.toStringAsFixed(1)} km',
                  highlight: true,
                ),
                _MonthSummaryTile(
                  label: '跑步 (${monthRunRecords.length})',
                  value: '${monthRunKm.toStringAsFixed(1)} km',
                  color: const Color(0xFFFC5200),
                ),
                _MonthSummaryTile(
                  label: '單車 (${monthRideRecords.length})',
                  value: '${monthRideKm.toStringAsFixed(1)} km',
                  color: const Color(0xFF0284C7),
                ),
                _MonthSummaryTile(
                  label: '總時數',
                  value:
                      '${(monthTotalSeconds / 3600).toStringAsFixed(1)} hr',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  final String text;
  final int flex;
  final bool highlight;

  const _HeaderCell(this.text, {this.flex = 1, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      flex: flex,
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: highlight ? const Color(0xFFFC5200) : Colors.grey[700],
          ),
        ),
      ),
    );
  }
}

class _SelectedDayDetails extends StatelessWidget {
  final DateTime selectedDate;
  final List<ActivityRecord> records;
  final ValueChanged<ActivityRecord> onTapRecord;

  const _SelectedDayDetails({
    required this.selectedDate,
    required this.records,
    required this.onTapRecord,
  });

  @override
  Widget build(BuildContext context) {
    final label = DateFormat('yyyy/MM/dd').format(selectedDate);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$label 訓練明細',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 8),
            if (records.isEmpty)
              Text(
                '當日無運動紀錄（休息恢復日）',
                style: TextStyle(color: Colors.grey[600], fontSize: 13.5),
              )
            else
              ...records.map(
                (rec) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFFC5200).withValues(
                      alpha: 0.12,
                    ),
                    child: Icon(
                      rec.isRide ? Icons.directions_bike : Icons.directions_run,
                      color: const Color(0xFFFC5200),
                      size: 20,
                    ),
                  ),
                  title: Text(
                    rec.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${rec.typeDisplayName}・${rec.distanceKm.toStringAsFixed(2)} km・${rec.formattedDuration}・${rec.formattedPaceOrSpeed}',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => onTapRecord(rec),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MonthSummaryTile extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;
  final Color? color;

  const _MonthSummaryTile({
    required this.label,
    required this.value,
    this.highlight = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10.5, color: Colors.grey[600]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color: color ??
                  (highlight ? const Color(0xFFFC5200) : Colors.black87),
            ),
          ),
        ],
      ),
    );
  }
}

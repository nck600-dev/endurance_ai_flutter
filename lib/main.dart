import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'features/ai_coach/ai_coach_page.dart';
import 'features/calendar/calendar_page.dart';
import 'features/feed/feed_page.dart';
import 'features/live_track/live_track_page.dart';
import 'features/profile/profile_page.dart';
import 'models/activity_record.dart';
import 'services/live_track_service.dart';
import 'services/strava_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await LiveTrackService.initializeBackgroundService();
  } catch (_) {
    // 非支援平台（如測試環境）忽略背景服務初始化異常
  }
  runApp(const EnduranceAiApp());
}

class EnduranceAiApp extends StatelessWidget {
  const EnduranceAiApp({super.key});

  static const Color brandOrange = Color(0xFFFC5200);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EnduranceAI 運動助理',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: brandOrange,
          primary: brandOrange,
        ),
        scaffoldBackgroundColor: const Color(0xFFF7F7FA),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black87,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          centerTitle: false,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: brandOrange,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ),
      home: const MainNavigationShell(),
    );
  }
}

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() => _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  final StravaService _stravaService = StravaService();

  int _currentIndex = 0;
  List<ActivityRecord> _activities = const [];

  @override
  void initState() {
    super.initState();
    _loadCached();
  }

  Future<void> _loadCached() async {
    final cached = await _stravaService.loadCachedActivities();
    if (!mounted) return;
    setState(() => _activities = cached);
  }

  void _updateActivities(List<ActivityRecord> next) {
    setState(() => _activities = next);
  }

  void _switchToProfile() {
    setState(() => _currentIndex = 4);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      FeedPage(
        activities: _activities,
        onActivitiesChanged: _updateActivities,
        onOpenProfile: _switchToProfile,
      ),
      LiveTrackPage(onOpenProfile: _switchToProfile),
      CalendarPage(
        activities: _activities,
        onActivitiesChanged: _updateActivities,
      ),
      AiCoachPage(
        activities: _activities,
        onOpenProfile: _switchToProfile,
      ),
      ProfilePage(
        activities: _activities,
        onActivitiesChanged: _updateActivities,
      ),
    ];

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        backgroundColor: Colors.white,
        indicatorColor: EnduranceAiApp.brandOrange.withValues(alpha: 0.14),
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dynamic_feed_outlined),
            selectedIcon: Icon(
              Icons.dynamic_feed,
              color: EnduranceAiApp.brandOrange,
            ),
            label: '動態',
          ),
          NavigationDestination(
            icon: Icon(Icons.my_location_outlined),
            selectedIcon: Icon(
              Icons.my_location,
              color: EnduranceAiApp.brandOrange,
            ),
            label: '即時追蹤',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(
              Icons.calendar_month,
              color: EnduranceAiApp.brandOrange,
            ),
            label: '月報表',
          ),
          NavigationDestination(
            icon: StopwatchVectorIcon(
              size: 24,
              color: Colors.black54,
            ),
            selectedIcon: StopwatchVectorIcon(
              size: 24,
              color: EnduranceAiApp.brandOrange,
              filled: true,
            ),
            label: 'AI 教練',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(
              Icons.person,
              color: EnduranceAiApp.brandOrange,
            ),
            label: '我',
          ),
        ],
      ),
    );
  }
}

/// 自繪「計時碼錶（Stopwatch）」向量圖示，供 AI 教練底部導覽分頁使用。
class StopwatchVectorIcon extends StatelessWidget {
  final double size;
  final Color color;
  final bool filled;

  const StopwatchVectorIcon({
    super.key,
    this.size = 24,
    required this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _StopwatchPainter(color: color, filled: filled),
    );
  }
}

class _StopwatchPainter extends CustomPainter {
  final Color color;
  final bool filled;

  const _StopwatchPainter({required this.color, required this.filled});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final strokeWidth = w * 0.085;

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.14)
      ..style = PaintingStyle.fill;

    final center = Offset(w * 0.5, h * 0.57);
    final radius = w * 0.36;

    // 錶盤底色（選取態）
    if (filled) {
      canvas.drawCircle(center, radius, fillPaint);
    }

    // 主錶圈
    canvas.drawCircle(center, radius, strokePaint);

    // 頂部計時按把（錶冠）
    final crownY = center.dy - radius - strokeWidth * 1.1;
    canvas.drawLine(
      Offset(center.dx - w * 0.11, crownY),
      Offset(center.dx + w * 0.11, crownY),
      strokePaint,
    );
    canvas.drawLine(
      Offset(center.dx, crownY),
      Offset(center.dx, center.dy - radius),
      strokePaint,
    );

    // 右上斜側分段歸零按把
    const sideAngle = -math.pi / 4;
    final sideStart = Offset(
      center.dx + math.cos(sideAngle) * radius,
      center.dy + math.sin(sideAngle) * radius,
    );
    final sideEnd = Offset(
      center.dx + math.cos(sideAngle) * (radius + w * 0.1),
      center.dy + math.sin(sideAngle) * (radius + w * 0.1),
    );
    canvas.drawLine(sideStart, sideEnd, strokePaint);

    // 12 點鐘刻度
    canvas.drawLine(
      Offset(center.dx, center.dy - radius + strokeWidth * 1.1),
      Offset(center.dx, center.dy - radius + strokeWidth * 2.0),
      strokePaint,
    );

    // 指針（指向約 10 分鐘／2 點方向）
    const handAngle = -math.pi / 3;
    final handEnd = Offset(
      center.dx + math.cos(handAngle) * (radius * 0.6),
      center.dy + math.sin(handAngle) * (radius * 0.6),
    );
    canvas.drawLine(center, handEnd, strokePaint);

    // 中心軸點
    canvas.drawCircle(
      center,
      strokeWidth * 0.7,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _StopwatchPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.filled != filled;
  }
}

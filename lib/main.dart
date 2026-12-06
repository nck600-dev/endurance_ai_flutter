import 'package:flutter/material.dart';
import 'features/ai_coach/ai_coach_screen.dart';
import 'features/calendar/calendar_screen.dart';
import 'features/feed/feed_screen.dart';
import 'features/profile/profile_screen.dart';

void main() {
  runApp(const EnduranceAiApp());
}

class EnduranceAiApp extends StatelessWidget {
  const EnduranceAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EnduranceAI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFC5200),
          primary: const Color(0xFFFC5200),
        ),
        scaffoldBackgroundColor: const Color(0xFFF3F4F6),
      ),
      home: const MainShellPage(),
    );
  }
}

class MainShellPage extends StatefulWidget {
  const MainShellPage({super.key});

  @override
  State<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends State<MainShellPage> {
  int _idx = 0;

  static const _titles = ['運動動態', '月報表', 'AI 教練', '個人設定'];
  static const _pages = [
    FeedScreen(),
    CalendarScreen(),
    AiCoachScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: (_idx == 0 || _idx == 1) ? null : AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: Text(_titles[_idx], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
      ),
      body: _pages[_idx],
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white,
        selectedIndex: _idx,
        indicatorColor: const Color(0xFFFC5200).withValues(alpha: 0.14),
        onDestinationSelected: (i) => setState(() => _idx = i),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.directions_run),
            selectedIcon: Icon(Icons.directions_run, color: Color(0xFFFC5200)),
            label: '動態',
          ),
          const NavigationDestination(
            icon: Icon(Icons.calendar_month),
            selectedIcon: Icon(Icons.calendar_month, color: Color(0xFFFC5200)),
            label: '月報表',
          ),
          NavigationDestination(
            icon: CustomPaint(size: const Size(22, 22), painter: StopwatchPainter(Colors.grey.shade700)),
            selectedIcon: CustomPaint(size: const Size(22, 22), painter: StopwatchPainter(const Color(0xFFFC5200))),
            label: 'AI 教練',
          ),
          const NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: Color(0xFFFC5200)),
            label: '我',
          ),
        ],
      ),
    );
  }
}

class StopwatchPainter extends CustomPainter {
  final Color color;
  StopwatchPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final cx = size.width / 2;
    final cy = size.height * 0.56;
    final r = size.shortestSide * 0.36;
    canvas.drawCircle(Offset(cx, cy), r, p);
    canvas.drawLine(Offset(cx - r * 0.35, cy - r - 3), Offset(cx + r * 0.35, cy - r - 3), p);
    canvas.drawLine(Offset(cx + r * 0.65, cy - r * 0.65), Offset(cx + r * 0.95, cy - r * 0.95), p);
    canvas.drawLine(Offset(cx, cy), Offset(cx + r * 0.45, cy - r * 0.45), p);
  }

  @override
  bool shouldRepaint(covariant StopwatchPainter oldDelegate) => oldDelegate.color != color;
}
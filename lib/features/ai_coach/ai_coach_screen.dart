import 'package:flutter/material.dart';
import '../../services/gemini_service.dart';
import '../../services/strava_service.dart';

class AiCoachScreen extends StatefulWidget {
  const AiCoachScreen({super.key});

  @override
  State<AiCoachScreen> createState() => _AiCoachScreenState();
}

class _AiCoachScreenState extends State<AiCoachScreen> {
  String _report = '點擊下方按鈕，AI 教練將根據您近期的跑步與單車負荷生成訓練評估報告。';
  bool _loading = false;

  Future<void> _generate() async {
    setState(() => _loading = true);
    final acts = await StravaService.loadCachedActivities();
    final res = await GeminiService.generateCoachReport(acts);
    if (mounted) {
      setState(() {
        _report = res;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFC5200),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _loading ? null : _generate,
            icon: const Icon(Icons.timer),
            label: Text(_loading ? 'AI 教練分析中...' : '生成近期訓練評估與課表建議', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Card(
              color: Colors.white,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Text(_report, style: const TextStyle(fontSize: 15, height: 1.6)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
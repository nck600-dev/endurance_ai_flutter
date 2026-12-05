import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/activity_record.dart';
import '../../services/gemini_service.dart';

/// AI 教練分頁：一鍵生成近期訓練負荷分析與下週週期課表建議。
class AiCoachPage extends StatefulWidget {
  final List<ActivityRecord> activities;
  final VoidCallback onOpenProfile;

  const AiCoachPage({
    super.key,
    required this.activities,
    required this.onOpenProfile,
  });

  @override
  State<AiCoachPage> createState() => _AiCoachPageState();
}

class _AiCoachPageState extends State<AiCoachPage> {
  final GeminiService _geminiService = GeminiService();
  final TextEditingController _goalController = TextEditingController();

  bool _loading = false;
  GeminiResult? _result;
  String? _error;

  static const _presetGoals = [
    '半程馬拉松耐力與配速提升',
    '全馬有氧打底（80/20 訓練法）',
    '百 K 單車長距離爬坡耐力',
    '高強度週後的減量恢復與修復',
  ];

  @override
  void dispose() {
    _goalController.dispose();
    super.dispose();
  }

  Future<void> _generatePlan() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _geminiService.generateWeeklyTrainingPlan(
        recentActivities: widget.activities,
        userGoal: _goalController.text,
      );
      if (!mounted) return;
      setState(() => _result = res);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final cutoff7 = now.subtract(const Duration(days: 7));
    final cutoff30 = now.subtract(const Duration(days: 30));

    final last7 = widget.activities.where((a) => a.date.isAfter(cutoff7)).toList();
    final last30 =
        widget.activities.where((a) => a.date.isAfter(cutoff30)).toList();

    final km7 = last7.fold<double>(0, (sum, a) => sum + a.distanceKm);
    final km30 = last30.fold<double>(0, (sum, a) => sum + a.distanceKm);

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI 運動教練'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            elevation: 0,
            color: const Color(0xFFFFF8F4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: const BorderSide(color: Color(0xFFFFD8C2)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.timer_outlined, color: Color(0xFFFC5200)),
                      SizedBox(width: 8),
                      Text(
                        '近期訓練負荷摘要',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _LoadMetric(
                        label: '近 7 天總量',
                        value: '${km7.toStringAsFixed(1)} km',
                        sub: '${last7.length} 次訓練',
                      ),
                      _LoadMetric(
                        label: '近 30 天總量',
                        value: '${km30.toStringAsFixed(1)} km',
                        sub: '${last30.length} 次訓練',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _goalController,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: '本週訓練目標或身體狀態備註（選填）',
              hintText: '例如：目標 12 月半馬破 1:45，目前小腿微緊繃...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _presetGoals
                .map(
                  (goal) => ActionChip(
                    label: Text(goal, style: const TextStyle(fontSize: 12)),
                    onPressed: () {
                      setState(() => _goalController.text = goal);
                    },
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _loading ? null : _generatePlan,
              icon: _loading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.auto_awesome),
              label: Text(
                _loading ? '正在計算負荷並生成課表...' : '一鍵生成訓練負荷評估與週期課表',
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.red.shade50,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.red.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _error!,
                    style: TextStyle(color: Colors.red.shade900, height: 1.5),
                  ),
                  if (_error!.contains('API Key')) ...[
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: widget.onOpenProfile,
                      icon: const Icon(Icons.key),
                      label: const Text('前往設定 Gemini API Key'),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (_result != null) ...[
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
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFC5200).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _result!.usedFallback
                                ? '備援模型：${_result!.modelUsed}'
                                : '模型：${_result!.modelUsed}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFFC5200),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: '複製課表內容',
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: _result!.text),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已複製 AI 課表建議')),
                            );
                          },
                          icon: const Icon(Icons.copy, size: 20),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    SelectableText(
                      _result!.text,
                      style: const TextStyle(fontSize: 14.5, height: 1.65),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoadMetric extends StatelessWidget {
  final String label;
  final String value;
  final String sub;

  const _LoadMetric({
    required this.label,
    required this.value,
    required this.sub,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[700])),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFFFC5200),
            ),
          ),
          Text(sub, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
        ],
      ),
    );
  }
}

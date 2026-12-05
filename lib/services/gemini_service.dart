import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/activity_record.dart';

/// 呼叫 Gemini API 產生繁體中文單趟運動講評與週期課表建議。
class GeminiService {
  static const _kApiKeyPref = 'gemini_api_key';
  static const String primaryModel = 'gemini-3.8-flash';
  static const String fallbackModel = 'gemini-3.5-flash-lite';

  Future<String> loadApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(_kApiKeyPref) ?? '').trim();
  }

  Future<void> saveApiKey(String apiKey) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiKeyPref, apiKey.trim());
  }

  /// 產生單趟運動的繁體中文專業講評。
  Future<GeminiResult> generateActivityReview(ActivityRecord activity) async {
    final dateStr = DateFormat('yyyy-MM-dd HH:mm').format(activity.date);
    final prompt = '''
你是一位專精於馬拉松與長距離耐力單車的台灣專業運動教練，請一律使用「繁體中文」回覆，語氣精準、具體且具鼓勵性。

請針對以下單趟運動紀錄撰寫專業訓練講評（約 250~400 字，條列重點）：
- 活動名稱：${activity.title}
- 運動類型：${activity.typeDisplayName}
- 日期時間：$dateStr
- 總距離：${activity.distanceKm.toStringAsFixed(2)} 公里
- 移動時間：${activity.formattedDuration}
- ${activity.paceLabel}：${activity.formattedPaceOrSpeed}
- 總爬升：${activity.elevationGainMeters.round()} 公尺
- 平均心率：${activity.averageHeartrate != null ? '${activity.averageHeartrate!.round()} bpm' : '無數據'}
- 最高心率：${activity.maxHeartrate != null ? '${activity.maxHeartrate!.round()} bpm' : '無數據'}
- 步頻／踏頻：${activity.formattedCadence}
- 使用裝備：${activity.gearName ?? '未記錄'}
- 紀錄裝置：${activity.deviceName ?? '未記錄'}
- 運動筆記：${activity.description ?? '無'}

請包含以下三個段落：
1. **本趟表現亮點與強度判讀**（根據距離、配速/均速、心率與爬升判斷屬於有氧恢復、穩態耐力或閾值刺激）。
2. **技術與負荷觀察**（分析步頻/踏頻、爬升效率或心率飄移提醒）。
3. **接下來 48 小時恢復與訓練銜接建議**。
''';

    return _generateWithFallback(prompt);
  }

  /// 根據近期運動紀錄產生訓練負荷分析與下週週期課表建議。
  Future<GeminiResult> generateWeeklyTrainingPlan({
    required List<ActivityRecord> recentActivities,
    String userGoal = '',
  }) async {
    final now = DateTime.now();
    final cutoff30 = now.subtract(const Duration(days: 30));
    final cutoff7 = now.subtract(const Duration(days: 7));

    final last30 = recentActivities
        .where((a) => a.date.isAfter(cutoff30))
        .take(25)
        .toList();
    final last7 = recentActivities.where((a) => a.date.isAfter(cutoff7)).toList();

    final runKm7 = last7
        .where((a) => a.isRun)
        .fold<double>(0, (sum, a) => sum + a.distanceKm);
    final rideKm7 = last7
        .where((a) => a.isRide)
        .fold<double>(0, (sum, a) => sum + a.distanceKm);
    final runKm30 = last30
        .where((a) => a.isRun)
        .fold<double>(0, (sum, a) => sum + a.distanceKm);
    final rideKm30 = last30
        .where((a) => a.isRide)
        .fold<double>(0, (sum, a) => sum + a.distanceKm);

    final summaryLines = last30.isEmpty
        ? '（近 30 天尚無同步紀錄，請先以建立基礎有氧與規律運動習慣為原則規劃）'
        : last30.map((a) {
            final d = DateFormat('MM/dd').format(a.date);
            final hr = a.averageHeartrate != null
                ? ', 心率 ${a.averageHeartrate!.round()}bpm'
                : '';
            return '- $d | ${a.typeDisplayName} | ${a.distanceKm.toStringAsFixed(1)}km | ${a.formattedDuration} | ${a.formattedPaceOrSpeed} | 爬升 ${a.elevationGainMeters.round()}m$hr';
          }).join('\n');

    final prompt = '''
你是一位台灣頂尖耐力運動科學化教練（擅長跑步與公路車週期化訓練），請一律使用「繁體中文」回覆。

【使用者近況數據統計】
- 近 7 天：跑步 ${runKm7.toStringAsFixed(1)} km、單車 ${rideKm7.toStringAsFixed(1)} km（共 ${last7.length} 次訓練）
- 近 30 天：跑步 ${runKm30.toStringAsFixed(1)} km、單車 ${rideKm30.toStringAsFixed(1)} km（共 ${last30.length} 次訓練）
- 使用者目標與備註：${userGoal.trim().isEmpty ? '維持良好心肺耐力、安全漸進提升體能' : userGoal.trim()}

【近期訓練明細】
$summaryLines

請輸出以下完整週期分析報告：
1. **近期訓練負荷與疲勞風險評估**：評估跑量/騎乘量趨勢、強度平衡（80/20 法則）與需要注意的過勞訊號。
2. **週期訓練階段定位**：建議目前處於基礎期、強化期或減量恢復期，並說明原因。
3. **下週（週一至週日）每日具體課表**：清楚列出每天的運動項目、時間或距離、目標配速/心率區間與休息日安排。
4. **補給與恢復重點提醒**。
''';

    return _generateWithFallback(prompt);
  }

  Future<GeminiResult> _generateWithFallback(String prompt) async {
    final apiKey = await loadApiKey();
    if (apiKey.isEmpty) {
      throw GeminiApiException(
        '尚未設定 Gemini API Key，請先前往「我（個人設定）」分頁貼入並儲存您的 API Key。',
      );
    }

    try {
      final text = await _callGeminiModel(
        model: primaryModel,
        apiKey: apiKey,
        prompt: prompt,
      );
      return GeminiResult(text: text, modelUsed: primaryModel, usedFallback: false);
    } on GeminiApiException catch (primaryError) {
      // 若為 API Key 無效或權限問題（401/403），直接回報不需再試備援模型
      if (primaryError.statusCode == 401 || primaryError.statusCode == 403) {
        rethrow;
      }
      try {
        final fallbackText = await _callGeminiModel(
          model: fallbackModel,
          apiKey: apiKey,
          prompt: prompt,
        );
        return GeminiResult(
          text: fallbackText,
          modelUsed: fallbackModel,
          usedFallback: true,
          primaryFailureReason: primaryError.message,
        );
      } on GeminiApiException catch (fallbackError) {
        throw GeminiApiException(
          '主模型（$primaryModel）失敗：${primaryError.message}\n'
          '備援模型（$fallbackModel）亦失敗：${fallbackError.message}',
          statusCode: fallbackError.statusCode ?? primaryError.statusCode,
        );
      }
    }
  }

  Future<String> _callGeminiModel({
    required String model,
    required String apiKey,
    required String prompt,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
    );

    http.Response response;
    try {
      response = await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'x-goog-api-key': apiKey,
            },
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': prompt},
                  ],
                },
              ],
              'generationConfig': {
                'temperature': 0.7,
                'maxOutputTokens': 2048,
              },
            }),
          )
          .timeout(const Duration(seconds: 45));
    } catch (e) {
      throw GeminiApiException('網路連線異常或逾時（$e）');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw GeminiApiException(
        _formatHttpError(response.statusCode, response.body),
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) {
      final promptFeedback = decoded['promptFeedback'];
      throw GeminiApiException(
        'Gemini 未回傳有效內容（$promptFeedback）',
        statusCode: response.statusCode,
      );
    }

    final first = candidates.first as Map<String, dynamic>;
    final content = first['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>? ?? const [];
    final text = parts
        .whereType<Map<String, dynamic>>()
        .map((p) => p['text']?.toString() ?? '')
        .join('\n')
        .trim();

    if (text.isEmpty) {
      throw GeminiApiException('Gemini 回應內容為空，請稍後重試。');
    }
    return text;
  }

  String _formatHttpError(int statusCode, String body) {
    String detail = '';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded['error'] is Map) {
        final err = decoded['error'] as Map<String, dynamic>;
        detail = err['message']?.toString() ?? '';
      }
    } catch (_) {
      detail = body;
    }

    final hint = switch (statusCode) {
      400 => '請求格式或參數無效（HTTP 400）',
      401 => 'API Key 未授權或無效（HTTP 401）',
      403 => 'API Key 權限不足或已遭停用（HTTP 403）',
      404 => '指定的 Gemini 模型端點不存在或尚未開放（HTTP 404）',
      429 => '已超過 API 呼叫配額或速率限制（HTTP 429）',
      500 => 'Gemini 伺服器內部錯誤（HTTP 500）',
      503 => 'Gemini 服務暫時忙碌中（HTTP 503）',
      _ => 'HTTP 錯誤 $statusCode',
    };

    return detail.isNotEmpty ? '$hint：$detail' : hint;
  }
}

class GeminiResult {
  final String text;
  final String modelUsed;
  final bool usedFallback;
  final String? primaryFailureReason;

  const GeminiResult({
    required this.text,
    required this.modelUsed,
    required this.usedFallback,
    this.primaryFailureReason,
  });
}

class GeminiApiException implements Exception {
  final String message;
  final int? statusCode;

  const GeminiApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/activity_record.dart';

class GeminiService {
  static const String _apiKeyPref = 'gemini_api_key';

  static Future<String> generateCoachReport(List<ActivityRecord> activities) async {
    final prefs = await SharedPreferences.getInstance();
    final apiKey = (prefs.getString(_apiKeyPref) ?? '').trim();
    if (apiKey.isEmpty) {
      return '⚠️ 尚未設定 Gemini API Key，請先前往「我」分頁貼上並儲存您的 API Key。';
    }
    if (activities.isEmpty) {
      return '目前尚無運動紀錄可供分析，請先在「動態」分頁同步 Strava 資料。';
    }

    final recent = activities.take(15).map((a) =>
        '${a.date} | ${a.type} | ${a.name} | ${a.distKm}km | ${a.timeMin.round()}分 | ${a.paceOrSpeed} | 心率:${a.avgHr.isEmpty ? "無" : a.avgHr}').join('\n');

    final prompt = '''
你是一位專業耐力運動教練（跑步與自行車）。請根據以下運動員近期的訓練紀錄，使用繁體中文給出精準、具體的評估與下週課表建議（包含有氧基礎、訓練負荷評估、恢復建議）：

$recent
''';

    return _callGemini(apiKey, prompt);
  }

  static Future<String> analyzeSingleActivity(ActivityRecord a) async {
    final prefs = await SharedPreferences.getInstance();
    final apiKey = (prefs.getString(_apiKeyPref) ?? '').trim();
    if (apiKey.isEmpty) {
      return '⚠️ 尚未設定 Gemini API Key，請先前往「我」分頁貼上金鑰。';
    }
    final prompt = '''
你是一位專業耐力運動教練，請用繁體中文針對這筆單次訓練給出 150 字以內的專業講評與恢復建議：
日期：${a.date}
項目：${a.type} - ${a.name}
距離：${a.distKm} km
時間：${a.timeMin.round()} 分鐘
配速/均速：${a.paceOrSpeed}
爬升：${a.elevGain.isEmpty ? "無" : a.elevGain}
平均心率：${a.avgHr.isEmpty ? "無" : a.avgHr}
裝備：${a.gearName.isEmpty ? "未記錄" : a.gearName}
''';
    return _callGemini(apiKey, prompt);
  }

  static Future<String> _callGemini(String apiKey, String prompt) async {
    const models = ['gemini-3.8-flash', 'gemini-3.5-flash-lite'];
    String lastErr = '';
    for (final model in models) {
      try {
        final res = await http.post(
          Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt}
                ]
              }
            ]
          }),
        );
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body);
          final text = data['candidates']?[0]?['content']?['parts']?[0]?['text']?.toString();
          if (text != null && text.isNotEmpty) return text;
        } else {
          lastErr = 'HTTP ${res.statusCode}: ${res.body}';
        }
      } catch (e) {
        lastErr = e.toString();
      }
    }
    return '❌ AI 教練生成失敗：$lastErr';
  }
}
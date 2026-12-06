import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../services/strava_service.dart';
import '../feed/livecoach_viewer_page.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const int _currentBuild = int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 1);
  static const String _versionJsonUrl =
      'https://github.com/nck600-dev/endurance_ai_flutter/releases/download/latest/version.json';

  final _cookieCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();
  final _geminiCtrl = TextEditingController();
  final _liveCoachUrlCtrl = TextEditingController();
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _cookieCtrl.text = p.getString('strava_session_cookie') ?? '';
      _tokenCtrl.text = p.getString('strava_oauth_token') ?? '';
      _geminiCtrl.text = p.getString('gemini_api_key') ?? '';
      _liveCoachUrlCtrl.text = p.getString(LiveCoachViewerPage.prefKey) ?? '';
    });
  }

  Future<void> _saveAll() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('strava_session_cookie', _cookieCtrl.text.trim());
    await p.setString('strava_oauth_token', _tokenCtrl.text.trim());
    await p.setString('gemini_api_key', _geminiCtrl.text.trim());
    await p.setString(LiveCoachViewerPage.prefKey, _liveCoachUrlCtrl.text.trim());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ 設定已儲存')));
    }
  }

  Future<void> _checkAppUpdate() async {
    setState(() => _checkingUpdate = true);
    try {
      final res = await http.get(Uri.parse(_versionJsonUrl));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final latestCode = (data['versionCode'] as num?)?.toInt() ?? 0;
      final latestName = (data['versionName'] ?? '').toString();
      final apkUrl = (data['apkUrl'] ?? '').toString();

      if (!mounted) return;
      if (latestCode > _currentBuild && apkUrl.isNotEmpty) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('發現新版本', style: TextStyle(fontWeight: FontWeight.bold)),
            content: Text('目前版本：Build $_currentBuild\n最新版本：$latestName (Build $latestCode)\n\n點擊下載後可直接覆蓋安裝更新，原有紀錄與設定皆會保留。'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('稍後')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFC5200), foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('立即下載更新'),
              ),
            ],
          ),
        );
        if (confirm == true) {
          await launchUrl(Uri.parse(apkUrl), mode: LaunchMode.externalApplication);
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('✅ 目前已是最新版本 (Build $_currentBuild)')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('檢查更新失敗：$e')));
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _openStravaWebLogin() async {
    final importedCount = await Navigator.push<int>(
      context,
      MaterialPageRoute(builder: (_) => const StravaWebLoginPage()),
    );
    await _loadPrefs();
    if (mounted && importedCount != null && importedCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('✅ Strava 登入成功，已自動匯入 $importedCount 筆運動紀錄！')),
      );
    }
  }

  Future<void> _saveAndOpenLiveCoach() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(LiveCoachViewerPage.prefKey, _liveCoachUrlCtrl.text.trim());
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const LiveCoachViewerPage()),
    );
    await _loadPrefs();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _section('1. Strava 資料連線設定', [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFC5200),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onPressed: _openStravaWebLogin,
              icon: const Icon(Icons.login),
              label: const Text('開啟 Strava 網頁一鍵登入並同步', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _tokenCtrl,
            decoration: const InputDecoration(labelText: 'Strava OAuth Access Token（選填）', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _cookieCtrl,
            decoration: const InputDecoration(labelText: 'Strava 網頁 Cookie（選填）', border: OutlineInputBorder()),
          ),
        ]),
        const SizedBox(height: 14),
        _section('2. Gemini AI 教練金鑰', [
          TextField(
            controller: _geminiCtrl,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Gemini API Key (AIza...)', border: OutlineInputBorder()),
          ),
        ]),
        const SizedBox(height: 14),
        _section('3. Zepp OS 手錶 LiveCoach 即時追蹤網址', [
          TextField(
            controller: _liveCoachUrlCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'LiveCoach 追蹤網頁 URL',
              hintText: 'https://xxx.trycloudflare.com/live.php?id=...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _saveAndOpenLiveCoach,
              icon: const Icon(Icons.watch, color: Color(0xFFFC5200)),
              label: const Text('儲存並立即查看 LiveCoach 畫面', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        _section('4. 版本資訊與線上更新 (Build $_currentBuild)', [
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _checkingUpdate ? null : _checkAppUpdate,
              icon: _checkingUpdate
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.system_update, color: Color(0xFFFC5200)),
              label: const Text('檢查並下載最新 APK 覆蓋更新', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ]),
        const SizedBox(height: 18),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1F2937),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          onPressed: _saveAll,
          child: const Text('儲存全部設定', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

class StravaWebLoginPage extends StatefulWidget {
  const StravaWebLoginPage({super.key});

  @override
  State<StravaWebLoginPage> createState() => _StravaWebLoginPageState();
}

class _StravaWebLoginPageState extends State<StravaWebLoginPage> {
  late final WebViewController _controller;
  bool _importing = false;
  bool _fetchingOverlay = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'StravaBridge',
        onMessageReceived: (JavaScriptMessage msg) async {
          if (_importing) return;
          _importing = true;
          final count = await StravaService.importFromStravaWebPayload(msg.message);
          if (mounted) {
            Navigator.pop(context, count);
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) async {
            if (url.contains('strava.com/dashboard') || url.contains('strava.com/athlete/training')) {
              if (mounted) setState(() => _fetchingOverlay = true);
              await _controller.runJavaScript('''
                Promise.all([1, 2, 3, 4].map(p =>
                  fetch('/athlete/training_activities?page=' + p + '&per_page=50', {
                    credentials: 'include',
                    headers: { 'X-Requested-With': 'XMLHttpRequest', 'Accept': 'application/json' }
                  })
                    .then(r => r.json())
                    .catch(() => ({models: []}))
                ))
                .then(pages => {
                  const all = pages.flatMap(x => x.models || []);
                  StravaBridge.postMessage(JSON.stringify({ models: all, cookie: document.cookie }));
                })
                .catch(err => console.log(err));
              ''');
            }
          },
        ),
      )
      ..loadRequest(Uri.parse('https://www.strava.com/login'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('登入 Strava 並自動匯入', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_fetchingOverlay)
            Container(
              color: Colors.black54,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: Color(0xFFFC5200)),
                        SizedBox(height: 14),
                        Text('登入成功，正在匯入 Strava 運動紀錄...', style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
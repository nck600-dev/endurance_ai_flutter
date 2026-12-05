import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../services/strava_service.dart';

class ProfileScreen extends StatefulWidget {
const ProfileScreen({super.key});

@override
State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
final _cookieCtrl = TextEditingController();
final _tokenCtrl = TextEditingController();
final _geminiCtrl = TextEditingController();
final _liveApiCtrl = TextEditingController();
final _liveViewCtrl = TextEditingController();
final _emailsCtrl = TextEditingController();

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
  _liveApiCtrl.text = p.getString('livetrack_api_url') ?? '';
  _liveViewCtrl.text = p.getString('livetrack_view_url') ?? '';
  _emailsCtrl.text = p.getString('livetrack_notify_emails') ?? '';
});
}

Future<void> _saveAll() async {
final p = await SharedPreferences.getInstance();
await p.setString('strava_session_cookie', _cookieCtrl.text.trim());
await p.setString('strava_oauth_token', _tokenCtrl.text.trim());
await p.setString('gemini_api_key', _geminiCtrl.text.trim());
await p.setString('livetrack_api_url', _liveApiCtrl.text.trim());
await p.setString('livetrack_view_url', _liveViewCtrl.text.trim());
await p.setString('livetrack_notify_emails', _emailsCtrl.text.trim());
if (mounted) {
  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('✅ 所有設定已儲存')));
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
        decoration: const InputDecoration(labelText: 'Strava OAuth Access Token（選填，官方 API 用）', border: OutlineInputBorder()),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _cookieCtrl,
        decoration: const InputDecoration(labelText: 'Strava 網頁 Cookie（選填，手動備援）', border: OutlineInputBorder()),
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
    _section('3. LiveTrack 親友地圖與發信通知設定', [
      TextField(
        controller: _emailsCtrl,
        decoration: const InputDecoration(
          labelText: '親友通知 Email（多組請用逗號分隔）',
          hintText: 'family@example.com, friend@example.com',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _liveApiCtrl,
        decoration: const InputDecoration(
          labelText: '後端接收座標與發信 API 網址 (live_api.php)',
          hintText: 'https://yourdomain.com/live_api.php',
          border: OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: _liveViewCtrl,
        decoration: const InputDecoration(
          labelText: '親友觀看即時地圖網頁網址 (live.php)',
          hintText: 'https://yourdomain.com/live.php',
          border: OutlineInputBorder(),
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
          await _controller.runJavaScript('''
            fetch('/athlete/training_activities?page=1&per_page=40', {
              headers: { 'X-Requested-With': 'XMLHttpRequest', 'Accept': 'application/json' }
            })
            .then(r => r.text())
            .then(txt => StravaBridge.postMessage(txt))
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
  body: WebViewWidget(controller: _controller),
);
}
}
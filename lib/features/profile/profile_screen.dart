import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        _section('1. Strava 資料連線設定', [
          TextField(
            controller: _tokenCtrl,
            decoration: const InputDecoration(labelText: 'Strava OAuth Access Token（優先使用）', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _cookieCtrl,
            decoration: const InputDecoration(labelText: 'Strava 網頁 Session Cookie（備援）', border: OutlineInputBorder()),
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
            backgroundColor: const Color(0xFFFC5200),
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
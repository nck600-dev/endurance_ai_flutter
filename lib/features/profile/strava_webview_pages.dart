import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../models/activity_record.dart';
import '../../services/strava_service.dart';

/// Strava OAuth 2.0 授權頁：攔截回呼 URL 中的 code 並換取 Token。
class StravaOAuthPage extends StatefulWidget {
  final Uri authorizeUri;

  const StravaOAuthPage({super.key, required this.authorizeUri});

  @override
  State<StravaOAuthPage> createState() => _StravaOAuthPageState();
}

class _StravaOAuthPageState extends State<StravaOAuthPage> {
  final StravaService _stravaService = StravaService();
  late final WebViewController _controller;
  bool _exchanging = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            if (request.url.startsWith(StravaService.oauthRedirectUri)) {
              _handleCallbackUrl(request.url);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(widget.authorizeUri);
  }

  Future<void> _handleCallbackUrl(String url) async {
    if (_exchanging) return;
    final uri = Uri.tryParse(url);
    final code = uri?.queryParameters['code'];
    final error = uri?.queryParameters['error'];

    if (error != null) {
      if (!mounted) return;
      Navigator.of(context).pop(false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Strava 授權已取消或遭拒絕：$error')),
      );
      return;
    }

    if (code == null || code.isEmpty) return;
    setState(() => _exchanging = true);

    try {
      await _stravaService.exchangeAuthorizationCode(code);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _exchanging = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('授權交換失敗：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Strava OAuth 2.0 授權')),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_exchanging)
            Container(
              color: Colors.black45,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('正在換取 Strava 授權 Token...'),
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

/// Strava 網頁登入攔截 Session Cookie 同步頁。
class StravaCookieLoginPage extends StatefulWidget {
  const StravaCookieLoginPage({super.key});

  @override
  State<StravaCookieLoginPage> createState() => _StravaCookieLoginPageState();
}

class _StravaCookieLoginPageState extends State<StravaCookieLoginPage> {
  final StravaService _stravaService = StravaService();
  late final WebViewController _controller;

  String _currentUrl = 'https://www.strava.com/login';
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) {
            if (mounted) {
              setState(() => _currentUrl = url);
            }
          },
        ),
      )
      ..loadRequest(Uri.parse('https://www.strava.com/login'));
  }

  Future<void> _captureCookieAndSync() async {
    setState(() => _syncing = true);
    try {
      // 1. 擷取可用之 document.cookie（供後續快速檢查）
      final rawCookie = await _controller.runJavaScriptReturningResult(
        'document.cookie',
      );
      final cookieStr = _unwrapJsString(rawCookie);
      if (cookieStr.isNotEmpty) {
        await _stravaService.saveWebSessionCookie(cookieStr);
      }

      // 2. 於同源頁面內直接夾帶完整瀏覽器 Session（含 HttpOnly Cookie）抓取訓練列表 JSON
      final rawPayload = await _controller.runJavaScriptReturningResult('''
        (async function() {
          try {
            const resp = await fetch('https://www.strava.com/athlete/training_activities?new_activity_only=false&per_page=30&page=1', {
              credentials: 'include',
              headers: {
                'X-Requested-With': 'XMLHttpRequest',
                'Accept': 'application/json'
              }
            });
            const text = await resp.text();
            return JSON.stringify({ status: resp.status, body: text });
          } catch (err) {
            return JSON.stringify({ status: 0, error: String(err) });
          }
        })()
      ''');

      final unwrapped = _unwrapJsString(rawPayload);
      final outer = jsonDecode(unwrapped) as Map<String, dynamic>;
      final status = (outer['status'] as num?)?.toInt() ?? 0;

      if (status < 200 || status >= 300) {
        throw Exception('Strava 回應 HTTP $status，請確認已完成網頁登入再試。');
      }

      final bodyText = outer['body']?.toString() ?? '';
      final records = await _stravaService.importFromStravaWebPayload(bodyText);
      if (!mounted) return;
      Navigator.of(context).pop<List<ActivityRecord>>(records);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('擷取同步失敗：$e')),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  String _unwrapJsString(Object? result) {
    if (result == null) return '';
    final str = result.toString();
    if (str.startsWith('"') && str.endsWith('"')) {
      try {
        final decoded = jsonDecode(str);
        return decoded?.toString() ?? '';
      } catch (_) {}
    }
    return str;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Strava 網頁登入同步'),
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: const Color(0xFFFFF5EF),
            child: Text(
              '請於下方登入 Strava 帳號後，點擊「擷取 Cookie 並同步活動」按鈕。（目前網址：$_currentUrl）',
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF9A3412)),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(child: WebViewWidget(controller: _controller)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: _syncing ? null : _captureCookieAndSync,
                  icon: _syncing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.cookie_outlined),
                  label: Text(
                    _syncing ? '正在同步活動資料...' : '擷取 Cookie 並同步活動',
                    style: const TextStyle(fontWeight: FontWeight.bold),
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

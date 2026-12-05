import 'dart:async';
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
  Completer<String>? _bridgeCompleter;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'StravaSyncBridge',
        onMessageReceived: (message) {
          final completer = _bridgeCompleter;
          if (completer != null && !completer.isCompleted) {
            completer.complete(message.message);
          }
        },
      )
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
    final completer = Completer<String>();
    _bridgeCompleter = completer;

    try {
      // 使用 JavaScriptChannel 非同步回傳，避免 Android WebView evaluateJavascript 無法 await Promise 的問題
      await _controller.runJavaScript('''
        (async function() {
          const result = { status: 0, cookie: document.cookie || '', body: '', error: '' };
          try {
            const csrfMeta = document.querySelector('meta[name="csrf-token"]');
            const csrfToken = csrfMeta ? csrfMeta.getAttribute('content') : '';
            const headers = {
              'X-Requested-With': 'XMLHttpRequest',
              'Accept': 'application/json'
            };
            if (csrfToken) {
              headers['X-CSRF-Token'] = csrfToken;
            }

            const endpoints = [
              '/athlete/training_activities?new_activity_only=false&per_page=30&page=1',
              '/dashboard/feed?feed_type=my_activity&num_entries=30'
            ];

            for (const ep of endpoints) {
              try {
                const resp = await fetch(ep, {
                  credentials: 'include',
                  headers: headers
                });
                result.status = resp.status;
                const text = await resp.text();
                const trimmed = (text || '').trim();
                if (resp.ok && (trimmed.startsWith('{') || trimmed.startsWith('['))) {
                  const parsed = JSON.parse(trimmed);
                  const hasList = (Array.isArray(parsed) && parsed.length > 0) ||
                    (Array.isArray(parsed.models) && parsed.models.length > 0) ||
                    (Array.isArray(parsed.entries) && parsed.entries.length > 0) ||
                    (Array.isArray(parsed.activities) && parsed.activities.length > 0);
                  if (hasList) {
                    result.body = trimmed;
                    break;
                  }
                }
              } catch (innerErr) {
                result.error = String(innerErr);
              }
            }

            // 若 JSON 端點受限或為空，改由目前登入後頁面 DOM 擷取活動卡片作為備援
            if (!result.body) {
              const fallback = [];
              const seen = new Set();
              const links = document.querySelectorAll('a[href*="/activities/"]');
              for (const link of links) {
                const href = link.getAttribute('href') || '';
                const m = href.match(/\\/activities\\/(\\d+)/);
                if (!m) continue;
                const id = m[1];
                if (seen.has(id)) continue;
                const title = (link.textContent || '').trim();
                if (!title) continue;
                seen.add(id);

                const card = link.closest('[data-testid="web-feed-entry"], .feed-entry, .activity, article, li, div') || link.parentElement;
                const cardText = card ? (card.innerText || '') : '';
                const distMatch = cardText.match(/(\\d+(?:\\.\\d+)?)\\s*(?:km|公里|mi)/i);
                const timeMatch = cardText.match(/(\\d+\\s*(?:小時|時|h)\\s*\\d+\\s*(?:分|m)|\\d+\\s*(?:分|分鐘)\\s*\\d+\\s*秒|\\d+:\\d+(?::\\d+)?)/i);
                const isRide = /騎乘|單車|Ride|Cycling/i.test(cardText);

                fallback.push({
                  id: id,
                  name: title,
                  type: isRide ? 'Ride' : 'Run',
                  distance: distMatch ? distMatch[0] : '0',
                  moving_time: timeMatch ? timeMatch[0] : '0'
                });
              }
              if (fallback.length > 0) {
                result.status = 200;
                result.body = JSON.stringify({ fallbackActivities: fallback });
              }
            }
          } catch (err) {
            result.error = String(err);
          }
          StravaSyncBridge.postMessage(JSON.stringify(result));
        })();
      ''');

      final rawMessage = await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () => jsonEncode({
          'status': 408,
          'error': 'WebView 擷取逾時，請確認網路連線正常後重試。',
        }),
      );

      final outer = jsonDecode(rawMessage) as Map<String, dynamic>;
      final cookieStr = (outer['cookie'] ?? '').toString().trim();
      if (cookieStr.isNotEmpty) {
        await _stravaService.saveWebSessionCookie(cookieStr);
      }

      final status = (outer['status'] as num?)?.toInt() ?? 0;
      final bodyText = outer['body']?.toString() ?? '';
      final jsError = outer['error']?.toString() ?? '';

      if (bodyText.isEmpty || status < 200 || status >= 300) {
        final detail = jsError.isNotEmpty ? '（$jsError）' : '';
        throw Exception(
          'Strava 回應 HTTP $status$detail，請先登入後點擊左上角頭像進入「我的活動／訓練紀錄」頁面再試。',
        );
      }

      final records = await _stravaService.importFromStravaWebPayload(bodyText);
      if (!mounted) return;
      Navigator.of(context).pop<List<ActivityRecord>>(records);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('擷取同步失敗：$e')),
      );
    } finally {
      _bridgeCompleter = null;
      if (mounted) setState(() => _syncing = false);
    }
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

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

/// Strava 網頁登入攔截 Session Cookie 同步頁（含分頁抓取與 GPS/心率補齊）。
class StravaCookieLoginPage extends StatefulWidget {
  const StravaCookieLoginPage({super.key});

  @override
  State<StravaCookieLoginPage> createState() => _StravaCookieLoginPageState();
}

class _StravaCookieLoginPageState extends State<StravaCookieLoginPage> {
  final StravaService _stravaService = StravaService();
  late final WebViewController _controller;

  String _currentUrl = 'https://www.strava.com/login';
  String _syncProgressText = '正在同步活動資料...';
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
          try {
            final decoded = jsonDecode(message.message);
            if (decoded is Map<String, dynamic> &&
                decoded['type'] == 'progress') {
              if (mounted) {
                setState(() {
                  _syncProgressText =
                      decoded['message']?.toString() ?? '正在同步...';
                });
              }
              return;
            }
          } catch (_) {}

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
    setState(() {
      _syncing = true;
      _syncProgressText = '正在抓取 Strava 活動列表...';
    });
    final completer = Completer<String>();
    _bridgeCompleter = completer;

    try {
      await _controller.runJavaScript('''
        (async function() {
          const postProgress = (msg) => {
            try {
              StravaSyncBridge.postMessage(JSON.stringify({ type: 'progress', message: msg }));
            } catch (_) {}
          };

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

            let allModels = [];
            // 1. 分頁抓取 /athlete/training_activities（最多 5 頁，確保當月超過 20 筆也能完整統計）
            for (let page = 1; page <= 5; page++) {
              postProgress('正在抓取 Strava 活動列表（第 ' + page + ' 頁）...');
              try {
                const resp = await fetch('/athlete/training_activities?new_activity_only=false&per_page=20&page=' + page, {
                  credentials: 'include',
                  headers: headers
                });
                result.status = resp.status;
                if (!resp.ok) break;
                const text = (await resp.text() || '').trim();
                if (!text.startsWith('{') && !text.startsWith('[')) break;
                const parsed = JSON.parse(text);
                const pageModels = Array.isArray(parsed)
                  ? parsed
                  : (Array.isArray(parsed.models) ? parsed.models : []);
                if (pageModels.length === 0) break;
                allModels = allModels.concat(pageModels);
                if (pageModels.length < 20) break;
              } catch (e) {
                result.error = String(e);
                break;
              }
            }

            // 2. 若 training_activities 無法取得，改抓 /dashboard/feed?feed_type=my_activity
            if (allModels.length === 0) {
              try {
                const resp = await fetch('/dashboard/feed?feed_type=my_activity&num_entries=30', {
                  credentials: 'include',
                  headers: headers
                });
                result.status = resp.status;
                const text = (await resp.text() || '').trim();
                if (resp.ok && text.startsWith('{')) {
                  const parsed = JSON.parse(text);
                  if (Array.isArray(parsed.entries)) {
                    for (const entry of parsed.entries) {
                      if (entry && entry.activity) allModels.push(entry.activity);
                    }
                  }
                }
              } catch (e) {
                result.error = String(e);
              }
            }

            // 3. 補齊最近活動的 GPS 座標流、心率、步頻與裝置/裝備資訊
            const enrichLimit = Math.min(allModels.length, 30);
            const downsample = (pts, maxPts) => {
              if (!Array.isArray(pts) || pts.length <= maxPts) return pts || [];
              const step = (pts.length - 1) / (maxPts - 1);
              const out = [];
              for (let i = 0; i < maxPts - 1; i++) {
                out.push(pts[Math.round(i * step)]);
              }
              out.push(pts[pts.length - 1]);
              return out;
            };

            for (let i = 0; i < enrichLimit; i += 5) {
              const batchEnd = Math.min(i + 5, enrichLimit);
              postProgress('正在補齊 GPS 軌跡與心率數據 (' + batchEnd + '/' + enrichLimit + ')...');
              await Promise.all(
                allModels.slice(i, batchEnd).map(async (item) => {
                  const actId = item && (item.id || item.entity_id);
                  if (!actId) return;

                  try {
                    const sResp = await fetch('/activities/' + actId + '/streams?stream_types%5B%5D=latlng&stream_types%5B%5D=heartrate&stream_types%5B%5D=cadence', {
                      credentials: 'include',
                      headers: headers
                    });
                    if (sResp.ok) {
                      const sText = (await sResp.text() || '').trim();
                      if (sText.startsWith('{')) {
                        const streams = JSON.parse(sText);
                        if (Array.isArray(streams.latlng) && streams.latlng.length > 0) {
                          item.latlngPoints = downsample(streams.latlng, 120);
                        }
                        if (Array.isArray(streams.heartrate) && streams.heartrate.length > 0) {
                          let sumHr = 0;
                          let maxHr = 0;
                          for (const hr of streams.heartrate) {
                            sumHr += hr;
                            if (hr > maxHr) maxHr = hr;
                          }
                          item.average_heartrate = sumHr / streams.heartrate.length;
                          item.max_heartrate = maxHr;
                        }
                        if (Array.isArray(streams.cadence) && streams.cadence.length > 0) {
                          const nonZero = streams.cadence.filter((c) => c > 0);
                          if (nonZero.length > 0) {
                            const sumCad = nonZero.reduce((a, b) => a + b, 0);
                            item.average_cadence = sumCad / nonZero.length;
                          }
                        }
                      }
                    }
                  } catch (_) {}

                  // 若還缺少路線或裝置/心率資訊，從單趟頁面 HTML 補抓
                  if (!item.latlngPoints || !item.average_heartrate || !item.device_name) {
                    try {
                      const pResp = await fetch('/activities/' + actId, { credentials: 'include' });
                      if (pResp.ok) {
                        const html = await pResp.text();
                        if (!item.latlngPoints && !item.summary_polyline) {
                          const polyMatch = html.match(/"summary_polyline"\s*:\s*"([^"]+)"/) || html.match(/"polyline"\s*:\s*"([^"]+)"/);
                          if (polyMatch) {
                            item.summary_polyline = polyMatch[1].replace(/\\\\/g, '\\\\');
                          }
                        }
                        if (!item.average_heartrate) {
                          const hrMatch = html.match(/"average_heartrate"\s*:\s*([0-9.]+)/);
                          if (hrMatch) item.average_heartrate = parseFloat(hrMatch[1]);
                        }
                        if (!item.max_heartrate) {
                          const maxHrMatch = html.match(/"max_heartrate"\s*:\s*([0-9.]+)/);
                          if (maxHrMatch) item.max_heartrate = parseFloat(maxHrMatch[1]);
                        }
                        if (!item.device_name) {
                          const devMatch = html.match(/"device_name"\s*:\s*"([^"]+)"/);
                          if (devMatch) item.device_name = devMatch[1];
                        }
                        if (!item.gear_name) {
                          const gearMatch = html.match(/"gear_name"\s*:\s*"([^"]+)"/);
                          if (gearMatch) item.gear_name = gearMatch[1];
                        }
                      }
                    } catch (_) {}
                  }
                })
              );
            }

            if (allModels.length > 0) {
              result.status = 200;
              result.body = JSON.stringify({ models: allModels });
            }

            // 4. 最終 DOM 備援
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
        const Duration(seconds: 75),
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
          'Strava 回應 HTTP $status$detail，請先登入後再試。',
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
                    _syncing ? _syncProgressText : '擷取 Cookie 並同步活動',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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

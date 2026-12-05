import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/activity_record.dart';
import '../../services/gemini_service.dart';
import '../../services/live_track_service.dart';
import '../../services/strava_service.dart';
import 'strava_webview_pages.dart';

/// 個人設定分頁：Strava 雙軌連線、Gemini API Key、LiveTrack 設定、CSV 匯入與版本檢查。
class ProfilePage extends StatefulWidget {
  final List<ActivityRecord> activities;
  final ValueChanged<List<ActivityRecord>> onActivitiesChanged;

  const ProfilePage({
    super.key,
    required this.activities,
    required this.onActivitiesChanged,
  });

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  static const _kGithubRepoKey = 'github_release_repo';

  final StravaService _stravaService = StravaService();
  final GeminiService _geminiService = GeminiService();
  final LiveTrackService _liveTrackService = LiveTrackService();

  final TextEditingController _clientIdCtrl = TextEditingController();
  final TextEditingController _clientSecretCtrl = TextEditingController();
  final TextEditingController _geminiKeyCtrl = TextEditingController();
  final TextEditingController _athleteNameCtrl = TextEditingController();
  final TextEditingController _liveApiUrlCtrl = TextEditingController();
  final TextEditingController _liveViewerUrlCtrl = TextEditingController();
  final TextEditingController _githubRepoCtrl = TextEditingController();

  StravaConnectionStatus? _stravaStatus;
  bool _hideGeminiKey = true;
  bool _hideClientSecret = true;
  bool _busy = false;
  String? _releaseCheckResult;

  @override
  void initState() {
    super.initState();
    _loadAllSettings();
  }

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    _clientSecretCtrl.dispose();
    _geminiKeyCtrl.dispose();
    _athleteNameCtrl.dispose();
    _liveApiUrlCtrl.dispose();
    _liveViewerUrlCtrl.dispose();
    _githubRepoCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAllSettings() async {
    final status = await _stravaService.getConnectionStatus();
    final geminiKey = await _geminiService.loadApiKey();
    final liveCfg = await _liveTrackService.loadConfig();
    final prefs = await SharedPreferences.getInstance();
    final repo = prefs.getString(_kGithubRepoKey) ?? '';

    if (!mounted) return;
    setState(() {
      _stravaStatus = status;
      _clientIdCtrl.text = status.clientId;
      _clientSecretCtrl.text = status.clientSecret;
      _geminiKeyCtrl.text = geminiKey;
      _athleteNameCtrl.text = liveCfg.athleteName;
      _liveApiUrlCtrl.text = liveCfg.apiUrl;
      _liveViewerUrlCtrl.text = liveCfg.viewerBaseUrl;
      _githubRepoCtrl.text = repo;
    });
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openWebCookieLogin() async {
    final records = await Navigator.of(context).push<List<ActivityRecord>>(
      MaterialPageRoute(builder: (_) => const StravaCookieLoginPage()),
    );
    if (records != null) {
      widget.onActivitiesChanged(records);
      await _loadAllSettings();
      _showSnack('已透過網頁 Cookie 同步 ${records.length} 筆運動紀錄');
    }
  }

  Future<void> _startOAuthLogin() async {
    await _stravaService.saveOAuthAppCredentials(
      clientId: _clientIdCtrl.text,
      clientSecret: _clientSecretCtrl.text,
    );

    try {
      final uri = await _stravaService.buildOAuthAuthorizeUri();
      if (!mounted) return;
      final ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => StravaOAuthPage(authorizeUri: uri)),
      );
      if (ok == true) {
        setState(() => _busy = true);
        final synced = await _stravaService.syncViaOAuth();
        widget.onActivitiesChanged(synced);
        await _loadAllSettings();
        _showSnack('OAuth 2.0 授權並同步成功（共 ${synced.length} 筆）');
      }
    } catch (e) {
      _showSnack('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _syncNow() async {
    setState(() => _busy = true);
    try {
      final status = await _stravaService.getConnectionStatus();
      List<ActivityRecord> synced;
      if (status.hasOAuthToken) {
        synced = await _stravaService.syncViaOAuth();
      } else if (status.hasWebCookie) {
        synced = await _stravaService.syncViaSavedWebCookie();
      } else {
        throw Exception('請先使用 OAuth 2.0 或網頁 Cookie 登入 Strava。');
      }
      widget.onActivitiesChanged(synced);
      await _loadAllSettings();
      _showSnack('同步完成，目前共有 ${synced.length} 筆紀錄');
    } catch (e) {
      _showSnack('同步失敗：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importCsv() async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;

      final file = picked.files.first;
      String csvText;
      if (file.bytes != null) {
        csvText = utf8.decode(file.bytes!, allowMalformed: true);
      } else if (file.path != null) {
        csvText = await File(file.path!).readAsString();
      } else {
        throw Exception('無法讀取所選 CSV 檔案內容。');
      }

      final merged = await _stravaService.importFromCsvContent(csvText);
      widget.onActivitiesChanged(merged);
      await _loadAllSettings();
      _showSnack('成功匯入離線 CSV，目前共有 ${merged.length} 筆紀錄');
    } catch (e) {
      _showSnack('CSV 匯入失敗：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveGeminiKey() async {
    await _geminiService.saveApiKey(_geminiKeyCtrl.text);
    _showSnack('已儲存 Gemini API Key 至本機偏好設定');
  }

  Future<void> _saveLiveTrackConfig() async {
    await _liveTrackService.saveConfig(
      apiUrl: _liveApiUrlCtrl.text,
      viewerBaseUrl: _liveViewerUrlCtrl.text,
      athleteName: _athleteNameCtrl.text.trim().isEmpty
          ? 'EnduranceAI 跑者'
          : _athleteNameCtrl.text,
    );
    _showSnack('已儲存 LiveTrack 後端設定');
  }

  Future<void> _checkGithubRelease() async {
    final repo = _githubRepoCtrl.text.trim();
    if (repo.isEmpty || !repo.contains('/')) {
      _showSnack('請輸入有效的 GitHub 儲存庫（格式：擁有者/專案名稱）');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kGithubRepoKey, repo);

    setState(() {
      _busy = true;
      _releaseCheckResult = null;
    });

    try {
      final resp = await http
          .get(
            Uri.parse('https://api.github.com/repos/$repo/releases/latest'),
            headers: const {'Accept': 'application/vnd.github+json'},
          )
          .timeout(const Duration(seconds: 12));

      if (resp.statusCode == 404) {
        throw Exception('找不到該儲存庫或尚未發佈任何 GitHub Release（HTTP 404）');
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('GitHub API 查詢失敗（HTTP ${resp.statusCode}）');
      }

      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final tag = data['tag_name']?.toString() ?? 'unknown';
      final name = data['name']?.toString() ?? tag;
      final publishedAt = data['published_at']?.toString() ?? '';
      final htmlUrl = data['html_url']?.toString() ?? '';
      final assets = data['assets'] as List<dynamic>? ?? const [];

      String? apkDownloadUrl;
      String? versionJsonSummary;
      for (final asset in assets.whereType<Map<String, dynamic>>()) {
        final assetName = asset['name']?.toString() ?? '';
        final dlUrl = asset['browser_download_url']?.toString() ?? '';
        if (assetName.endsWith('.apk')) {
          apkDownloadUrl = dlUrl;
        } else if (assetName == 'version.json' && dlUrl.isNotEmpty) {
          try {
            final vResp = await http
                .get(Uri.parse(dlUrl))
                .timeout(const Duration(seconds: 8));
            if (vResp.statusCode == 200) {
              final vData = jsonDecode(vResp.body) as Map<String, dynamic>;
              versionJsonSummary =
                  '版本號 v${vData['versionName']} (Build ${vData['versionCode']})';
            }
          } catch (_) {}
        }
      }

      if (!mounted) return;
      setState(() {
        _releaseCheckResult = [
          '最新版本：$name（Tag: $tag）',
          if (versionJsonSummary != null) versionJsonSummary,
          if (publishedAt.isNotEmpty) '發佈時間：$publishedAt',
          if (apkDownloadUrl != null) 'APK 下載連結：$apkDownloadUrl',
          if (htmlUrl.isNotEmpty) 'Release 頁面：$htmlUrl',
        ].join('\n');
      });
    } catch (e) {
      _showSnack('檢查更新失敗：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _stravaStatus;
    final lastSyncText = status?.lastSyncAt != null
        ? DateFormat('yyyy/MM/dd HH:mm').format(status!.lastSyncAt!.toLocal())
        : '尚未同步';

    return Scaffold(
      appBar: AppBar(title: const Text('我・個人設定')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SectionCard(
            icon: Icons.directions_run,
            title: 'Strava 雙軌同步與離線匯入',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '連線狀態：${status?.modeDisplayLabel ?? '載入中...'}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  '運動員：${status?.athleteName ?? '未綁定'}・快取 ${widget.activities.length} 筆・最後同步：$lastSyncText',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey[700]),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _openWebCookieLogin,
                    icon: const Icon(Icons.public),
                    label: const Text('WebView 登入 Strava（Cookie 免密鑰同步）'),
                  ),
                ),
                const SizedBox(height: 12),
                const Divider(),
                const SizedBox(height: 8),
                const Text(
                  '或使用 Strava 官方 OAuth 2.0 授權（自行填入開發者憑證）：',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _clientIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Strava Client ID',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _clientSecretCtrl,
                  obscureText: _hideClientSecret,
                  decoration: InputDecoration(
                    labelText: 'Strava Client Secret',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      onPressed: () => setState(
                        () => _hideClientSecret = !_hideClientSecret,
                      ),
                      icon: Icon(
                        _hideClientSecret
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _startOAuthLogin,
                        icon: const Icon(Icons.verified_user_outlined),
                        label: const Text('OAuth 授權'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _syncNow,
                        icon: const Icon(Icons.sync),
                        label: const Text('立即同步'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _importCsv,
                        icon: const Icon(Icons.upload_file),
                        label: const Text('匯入 activities.csv'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () async {
                                await _stravaService.disconnectStrava();
                                await _loadAllSettings();
                                _showSnack('已中斷 Strava 連線');
                              },
                        icon: const Icon(Icons.link_off, color: Colors.red),
                        label: const Text(
                          '中斷連線',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            icon: Icons.key_outlined,
            title: 'Gemini AI 教練金鑰設定',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '金鑰僅儲存於您手機本機（shared_preferences），系統預設呼叫 gemini-3.8-flash 並於失敗時自動備援 gemini-3.5-flash-lite。',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey[700]),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _geminiKeyCtrl,
                  obscureText: _hideGeminiKey,
                  decoration: InputDecoration(
                    labelText: 'Gemini API Key',
                    hintText: 'AIza...',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _hideGeminiKey = !_hideGeminiKey),
                      icon: Icon(
                        _hideGeminiKey
                            ? Icons.visibility
                            : Icons.visibility_off,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saveGeminiKey,
                    child: const Text('儲存 Gemini API Key'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            icon: Icons.share_location_outlined,
            title: 'LiveTrack 後端伺服器設定',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _athleteNameCtrl,
                  decoration: const InputDecoration(
                    labelText: '運動員顯示名稱',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _liveApiUrlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: '接收座標 API 網址（live_api.php）',
                    hintText: 'https://your-domain.com/livetrack/live_api.php',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _liveViewerUrlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: '親友觀看基礎網址（live.php，留空則自動推導）',
                    hintText: 'https://your-domain.com/livetrack/live.php',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saveLiveTrackConfig,
                    child: const Text('儲存 LiveTrack 設定'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _SectionCard(
            icon: Icons.system_update_outlined,
            title: '檢查 GitHub Release 最新版本',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _githubRepoCtrl,
                  decoration: const InputDecoration(
                    labelText: 'GitHub 儲存庫（owner/repo）',
                    hintText: '例如：yourname/endurance_ai_flutter',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _checkGithubRelease,
                    icon: const Icon(Icons.cloud_download_outlined),
                    label: const Text('檢查最新版本'),
                  ),
                ),
                if (_releaseCheckResult != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF7F7FA),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      _releaseCheckResult!,
                      style: const TextStyle(fontSize: 12.5, height: 1.5),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final Widget child;

  const _SectionCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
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
                Icon(icon, color: const Color(0xFFFC5200)),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

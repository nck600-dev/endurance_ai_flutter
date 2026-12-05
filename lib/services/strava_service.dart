import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/activity_record.dart';

/// 管理 Strava 雙軌同步（WebView Session Cookie + OAuth 2.0）、離線 CSV 匯入與本機快取。
class StravaService {
  static const _kActivitiesKey = 'cached_activities_v1';
  static const _kLastSyncKey = 'strava_last_sync_iso';
  static const _kSyncModeKey = 'strava_sync_mode';

  static const _kClientIdKey = 'strava_client_id';
  static const _kClientSecretKey = 'strava_client_secret';
  static const _kAccessTokenKey = 'strava_access_token';
  static const _kRefreshTokenKey = 'strava_refresh_token';
  static const _kExpiresAtKey = 'strava_expires_at';
  static const _kAthleteNameKey = 'strava_athlete_name';

  static const _kWebCookieKey = 'strava_web_cookie';

  static const String oauthRedirectUri = 'https://localhost/callback';

  Future<List<ActivityRecord>> loadCachedActivities() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kActivitiesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = ActivityRecord.decodeList(raw);
      list.sort((a, b) => b.date.compareTo(a.date));
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveActivities(List<ActivityRecord> records) async {
    final sorted = [...records]..sort((a, b) => b.date.compareTo(a.date));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kActivitiesKey, ActivityRecord.encodeList(sorted));
  }

  /// 合併新紀錄與既有本機快取（以 id 去重並保留既有詳細欄位）。
  Future<List<ActivityRecord>> mergeAndSaveActivities(
    List<ActivityRecord> incoming,
  ) async {
    final existing = await loadCachedActivities();
    final map = <String, ActivityRecord>{
      for (final item in existing) item.id: item,
    };

    for (final item in incoming) {
      final prev = map[item.id];
      if (prev == null) {
        map[item.id] = item;
      } else {
        map[item.id] = item.copyWith(
          gearName: item.gearName ?? prev.gearName,
          deviceName: item.deviceName ?? prev.deviceName,
          description: (item.description != null && item.description!.isNotEmpty)
              ? item.description
              : prev.description,
          calories: item.calories ?? prev.calories,
          routePoints:
              item.routePoints.isNotEmpty ? item.routePoints : prev.routePoints,
          summaryPolyline: item.summaryPolyline ?? prev.summaryPolyline,
        );
      }
    }

    final merged = map.values.toList()..sort((a, b) => b.date.compareTo(a.date));
    await saveActivities(merged);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLastSyncKey, DateTime.now().toIso8601String());
    return merged;
  }

  Future<void> clearCachedActivities() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kActivitiesKey);
  }

  Future<StravaConnectionStatus> getConnectionStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString(_kAccessTokenKey) ?? '';
    final webCookie = prefs.getString(_kWebCookieKey) ?? '';
    final athleteName = prefs.getString(_kAthleteNameKey);
    final syncMode = prefs.getString(_kSyncModeKey);
    final lastSyncStr = prefs.getString(_kLastSyncKey);
    final cached = await loadCachedActivities();

    return StravaConnectionStatus(
      hasOAuthToken: accessToken.isNotEmpty,
      hasWebCookie: webCookie.isNotEmpty,
      athleteName: athleteName,
      syncMode: syncMode,
      lastSyncAt:
          lastSyncStr != null ? DateTime.tryParse(lastSyncStr) : null,
      cachedCount: cached.length,
      clientId: prefs.getString(_kClientIdKey) ?? '',
      clientSecret: prefs.getString(_kClientSecretKey) ?? '',
    );
  }

  Future<void> saveOAuthAppCredentials({
    required String clientId,
    required String clientSecret,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kClientIdKey, clientId.trim());
    await prefs.setString(_kClientSecretKey, clientSecret.trim());
  }

  Future<Uri> buildOAuthAuthorizeUri() async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getString(_kClientIdKey)?.trim() ?? '';
    if (clientId.isEmpty) {
      throw Exception('請先於「個人設定」填入 Strava Client ID 與 Client Secret。');
    }
    return Uri.https('www.strava.com', '/oauth/authorize', {
      'client_id': clientId,
      'response_type': 'code',
      'redirect_uri': oauthRedirectUri,
      'approval_prompt': 'auto',
      'scope': 'read,activity:read_all',
    });
  }

  Future<void> exchangeAuthorizationCode(String code) async {
    final prefs = await SharedPreferences.getInstance();
    final clientId = prefs.getString(_kClientIdKey)?.trim() ?? '';
    final clientSecret = prefs.getString(_kClientSecretKey)?.trim() ?? '';
    if (clientId.isEmpty || clientSecret.isEmpty) {
      throw Exception('缺少 Strava Client ID 或 Client Secret，無法換取授權 Token。');
    }

    final response = await http.post(
      Uri.parse('https://www.strava.com/oauth/token'),
      body: {
        'client_id': clientId,
        'client_secret': clientSecret,
        'code': code,
        'grant_type': 'authorization_code',
      },
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Strava OAuth 授權失敗（HTTP ${response.statusCode}）：${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    await _persistOAuthTokenResponse(prefs, data);
  }

  Future<String> _getValidAccessToken() async {
    final prefs = await SharedPreferences.getInstance();
    final accessToken = prefs.getString(_kAccessTokenKey) ?? '';
    final refreshToken = prefs.getString(_kRefreshTokenKey) ?? '';
    final expiresAt = prefs.getInt(_kExpiresAtKey) ?? 0;

    if (accessToken.isEmpty) {
      throw Exception('尚未完成 Strava OAuth 2.0 授權。');
    }

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (expiresAt > 0 && nowSec >= expiresAt - 120) {
      final clientId = prefs.getString(_kClientIdKey)?.trim() ?? '';
      final clientSecret = prefs.getString(_kClientSecretKey)?.trim() ?? '';
      if (clientId.isEmpty || clientSecret.isEmpty || refreshToken.isEmpty) {
        throw Exception('Strava Token 已過期，請重新授權連線。');
      }
      final resp = await http.post(
        Uri.parse('https://www.strava.com/oauth/token'),
        body: {
          'client_id': clientId,
          'client_secret': clientSecret,
          'grant_type': 'refresh_token',
          'refresh_token': refreshToken,
        },
      );
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('Strava Token 自動更新失敗（HTTP ${resp.statusCode}），請重新授權。');
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      await _persistOAuthTokenResponse(prefs, data);
      return prefs.getString(_kAccessTokenKey) ?? '';
    }

    return accessToken;
  }

  Future<void> _persistOAuthTokenResponse(
    SharedPreferences prefs,
    Map<String, dynamic> data,
  ) async {
    await prefs.setString(
      _kAccessTokenKey,
      data['access_token']?.toString() ?? '',
    );
    await prefs.setString(
      _kRefreshTokenKey,
      data['refresh_token']?.toString() ?? '',
    );
    await prefs.setInt(
      _kExpiresAtKey,
      (data['expires_at'] as num?)?.toInt() ?? 0,
    );
    await prefs.setString(_kSyncModeKey, 'oauth');

    final athlete = data['athlete'] as Map<String, dynamic>?;
    if (athlete != null) {
      final first = athlete['firstname']?.toString() ?? '';
      final last = athlete['lastname']?.toString() ?? '';
      final fullName = '$first $last'.trim();
      if (fullName.isNotEmpty) {
        await prefs.setString(_kAthleteNameKey, fullName);
      }
    }
  }

  /// 透過 OAuth 2.0 抓取最近運動列表。
  Future<List<ActivityRecord>> syncViaOAuth({int perPage = 40}) async {
    final token = await _getValidAccessToken();
    final uri = Uri.https('www.strava.com', '/api/v3/athlete/activities', {
      'per_page': perPage.toString(),
      'page': '1',
    });

    final resp = await http.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('同步 Strava 活動失敗（HTTP ${resp.statusCode}）：${resp.body}');
    }

    final list = jsonDecode(resp.body) as List<dynamic>;
    final fetched = list
        .whereType<Map<String, dynamic>>()
        .map(ActivityRecord.fromStravaJson)
        .toList();

    return mergeAndSaveActivities(fetched);
  }

  /// 透過 OAuth 2.0 抓取單筆活動完整詳情（裝備、紀錄裝置、說明與高精度軌跡）。
  Future<ActivityRecord> fetchActivityDetail(ActivityRecord current) async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_kAccessTokenKey) ?? '';
    if (token.isEmpty) {
      return current;
    }

    final validToken = await _getValidAccessToken();
    final resp = await http.get(
      Uri.parse('https://www.strava.com/api/v3/activities/${current.id}'),
      headers: {'Authorization': 'Bearer $validToken'},
    );

    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('取得活動詳情失敗（HTTP ${resp.statusCode}）');
    }

    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final detailed = ActivityRecord.fromStravaJson(data);
    await mergeAndSaveActivities([detailed]);
    return detailed;
  }

  /// 儲存 WebView 登入攔截的 Session Cookie 並標記網頁同步模式。
  Future<void> saveWebSessionCookie(String cookieHeader) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kWebCookieKey, cookieHeader.trim());
    await prefs.setString(_kSyncModeKey, 'webview_cookie');
  }

  /// 解析 WebView 內同源 fetch 取得的 Strava 網頁訓練列表 JSON。
  Future<List<ActivityRecord>> importFromStravaWebPayload(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    List<dynamic> models = const [];
    if (decoded is Map<String, dynamic>) {
      if (decoded['models'] is List) {
        models = decoded['models'] as List<dynamic>;
      } else if (decoded['entries'] is List) {
        // /dashboard/feed?feed_type=my_activity 格式
        models = (decoded['entries'] as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map((e) => e['activity'] is Map<String, dynamic> ? e['activity'] : e)
            .toList();
      } else if (decoded['activities'] is List) {
        models = decoded['activities'] as List<dynamic>;
      } else if (decoded['fallbackActivities'] is List) {
        models = decoded['fallbackActivities'] as List<dynamic>;
      }
    } else if (decoded is List) {
      models = decoded;
    }

    final parsed = <ActivityRecord>[];
    for (final item in models) {
      if (item is! Map<String, dynamic>) continue;
      final id = (item['id'] ?? item['entity_id'] ?? '').toString();
      if (id.isEmpty) continue;

      final date = _parseWebDate(
            item['start_date_local_raw'] ??
                item['start_date'] ??
                item['start_time'] ??
                item['startDate'] ??
                item['date'],
          ) ??
          DateTime.now();

      double distMeters = 0;
      if (item['distance_raw'] != null || item['distance_meters'] != null) {
        distMeters = _toDouble(item['distance_raw'] ?? item['distance_meters']);
      } else {
        final distText = (item['distance'] ?? '').toString();
        final distNum = _extractFirstNumber(distText);
        if (distNum > 0) {
          if (distText.toLowerCase().contains('km') || distText.contains('公里')) {
            distMeters = distNum * 1000;
          } else if (distText.toLowerCase().contains('mi') || distText.contains('英里')) {
            distMeters = distNum * 1609.344;
          } else {
            distMeters = distNum < 400 ? distNum * 1000 : distNum;
          }
        }
      }

      int movingSec = _toInt(item['moving_time_raw']);
      if (movingSec <= 0) {
        movingSec = _parseFlexibleDurationSeconds(
          (item['moving_time'] ?? item['elapsed_time_raw'] ?? item['elapsed_time'] ?? '')
              .toString(),
        );
      }
      int elapsedSec = _toInt(item['elapsed_time_raw']);
      if (elapsedSec <= 0) {
        elapsedSec = _parseFlexibleDurationSeconds(
          (item['elapsed_time'] ?? '').toString(),
        );
      }
      if (elapsedSec <= 0) elapsedSec = movingSec;

      final elevRaw = item['elevation_gain_raw'] != null
          ? _toDouble(item['elevation_gain_raw'])
          : _extractFirstNumber(
              (item['total_elevation_gain'] ?? item['elevation_gain'] ?? '').toString(),
            );

      final poly = item['polyline']?.toString() ??
          item['summary_polyline']?.toString() ??
          (item['map'] is Map ? item['map']['summary_polyline']?.toString() : null);

      double? avgSpeed = _toDoubleOrNull(item['average_speed']);
      if (avgSpeed == null && distMeters > 0 && movingSec > 0) {
        avgSpeed = distMeters / movingSec;
      }

      parsed.add(
        ActivityRecord(
          id: id,
          date: date,
          type: (item['sport_type'] ?? item['type'] ?? 'Run').toString(),
          title: (item['name'] ?? item['activityName'] ?? 'Strava 網頁活動').toString(),
          distanceMeters: distMeters,
          movingTimeSeconds: movingSec,
          elapsedTimeSeconds: elapsedSec,
          averageSpeedMps: avgSpeed,
          elevationGainMeters: elevRaw,
          averageHeartrate: _toDoubleOrNull(item['average_heartrate']),
          maxHeartrate: _toDoubleOrNull(item['max_heartrate']),
          averageCadence: _toDoubleOrNull(item['average_cadence']),
          gearName: item['gear_name']?.toString(),
          deviceName: item['device_name']?.toString(),
          description: item['description']?.toString(),
          calories: _toDoubleOrNull(item['calories']),
          summaryPolyline: poly,
          routePoints: (poly != null && poly.isNotEmpty)
              ? ActivityRecord.decodePolyline(poly)
              : const [],
          source: 'strava_web',
        ),
      );
    }

    if (parsed.isEmpty) {
      throw Exception('未在 Strava 網頁回應中解析到活動紀錄，請確認已登入 Strava 帳號。');
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kSyncModeKey, 'webview_cookie');
    return mergeAndSaveActivities(parsed);
  }

  static DateTime? _parseWebDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) {
      final v = raw.toInt();
      if (v > 1000000000000) {
        return DateTime.fromMillisecondsSinceEpoch(v);
      }
      if (v > 1000000000) {
        return DateTime.fromMillisecondsSinceEpoch(v * 1000);
      }
    }
    return _parseFlexibleDate(raw.toString());
  }

  static double _extractFirstNumber(String raw) {
    final cleaned = raw.replaceAll(',', '');
    final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(cleaned);
    if (m == null) return 0;
    return double.tryParse(m.group(1)!) ?? 0;
  }

  static int _parseFlexibleDurationSeconds(String raw) {
    final base = _parseDurationSeconds(raw);
    if (base > 0) return base;

    int total = 0;
    final hourMatch = RegExp(r'(\d+)\s*(?:h|hr|hrs|小時|時)').firstMatch(raw);
    final minMatch = RegExp(r'(\d+)\s*(?:m|min|mins|分鐘|分)').firstMatch(raw);
    final secMatch = RegExp(r'(\d+)\s*(?:s|sec|secs|秒)').firstMatch(raw);
    if (hourMatch != null) total += int.parse(hourMatch.group(1)!) * 3600;
    if (minMatch != null) total += int.parse(minMatch.group(1)!) * 60;
    if (secMatch != null) total += int.parse(secMatch.group(1)!);
    return total;
  }

  /// 嘗試使用已攔截之 Cookie 直接向 Strava 網頁端點同步活動。
  Future<List<ActivityRecord>> syncViaSavedWebCookie() async {
    final prefs = await SharedPreferences.getInstance();
    final cookie = prefs.getString(_kWebCookieKey) ?? '';
    if (cookie.isEmpty) {
      throw Exception('尚未攔截到 Strava 網頁 Session Cookie，請先透過 WebView 登入。');
    }

    final resp = await http.get(
      Uri.parse(
        'https://www.strava.com/athlete/training_activities?new_activity_only=false&per_page=30&page=1',
      ),
      headers: {
        'Cookie': cookie,
        'X-Requested-With': 'XMLHttpRequest',
        'Accept': 'application/json',
        'User-Agent':
            'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36',
      },
    );

    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw Exception('Strava Session Cookie 已失效，請重新透過 WebView 登入。');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('網頁 Cookie 同步失敗（HTTP ${resp.statusCode}）');
    }

    return importFromStravaWebPayload(resp.body);
  }

  Future<void> disconnectStrava() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kAccessTokenKey);
    await prefs.remove(_kRefreshTokenKey);
    await prefs.remove(_kExpiresAtKey);
    await prefs.remove(_kAthleteNameKey);
    await prefs.remove(_kWebCookieKey);
    await prefs.remove(_kSyncModeKey);
  }

  /// 解析 Strava 匯出封存的 `activities.csv` 檔案內容並合併至快取。
  Future<List<ActivityRecord>> importFromCsvContent(String csvContent) async {
    final clean = csvContent.startsWith('\uFEFF')
        ? csvContent.substring(1)
        : csvContent;
    final rows = _parseCsvRows(clean);
    if (rows.length < 2) {
      throw Exception('CSV 檔案內容不足，請確認為有效的 Strava activities.csv。');
    }

    final headers = rows.first.map((h) => h.trim()).toList();
    int findCol(List<String> candidates) {
      for (final candidate in candidates) {
        final target = candidate.toLowerCase();
        for (int i = 0; i < headers.length; i++) {
          if (headers[i].toLowerCase() == target) {
            return i;
          }
        }
      }
      return -1;
    }

    final idCol = findCol(['Activity ID', '活動 ID', 'ID']);
    final dateCol = findCol(['Activity Date', '活動日期', 'Date']);
    final nameCol = findCol(['Activity Name', '活動名稱', 'Name', 'Title']);
    final typeCol = findCol(['Activity Type', '活動類型', 'Type']);
    final descCol = findCol(['Activity Description', '活動說明', 'Description']);
    final elapsedCol = findCol(['Elapsed Time', '經過時間']);
    final movingCol = findCol(['Moving Time', '移動時間']);
    final distCol = findCol(['Distance', '距離']);
    final elevCol = findCol(['Elevation Gain', '總爬升', '爬升']);
    final avgHrCol = findCol(['Average Heart Rate', '平均心率']);
    final maxHrCol = findCol(['Max Heart Rate', '最高心率']);
    final speedCol = findCol(['Average Speed', '平均速度']);
    final cadenceCol = findCol(['Average Cadence', '平均步頻', '平均踏頻']);
    final gearCol = findCol(['Activity Gear', 'Gear', '裝備']);
    final deviceCol = findCol(['Device', '裝置']);
    final calCol = findCol(['Calories', '卡路里']);

    if (dateCol == -1 && nameCol == -1) {
      throw Exception('找不到活動日期或名稱欄位，請確認 CSV 格式是否符合 Strava activities.csv。');
    }

    String cell(List<String> row, int col) {
      if (col < 0 || col >= row.length) return '';
      return row[col].trim();
    }

    final imported = <ActivityRecord>[];
    for (int r = 1; r < rows.length; r++) {
      final row = rows[r];
      if (row.every((c) => c.trim().isEmpty)) continue;

      final id = cell(row, idCol).isNotEmpty
          ? cell(row, idCol)
          : 'csv_${r}_${cell(row, dateCol).hashCode}';
      final date = _parseFlexibleDate(cell(row, dateCol)) ?? DateTime.now();
      final title = cell(row, nameCol).isNotEmpty ? cell(row, nameCol) : 'CSV 匯入活動';
      final type = cell(row, typeCol).isNotEmpty ? cell(row, typeCol) : 'Run';

      final elapsed = _parseDurationSeconds(cell(row, elapsedCol));
      final moving = _parseDurationSeconds(cell(row, movingCol));
      final resolvedMoving = moving > 0 ? moving : elapsed;

      final rawDist = _toDouble(cell(row, distCol));
      final avgSpeed = _toDoubleOrNull(cell(row, speedCol));
      double distMeters = rawDist;
      // Strava activities.csv 第一欄 Distance 通常以公里表示（例如 10.52）
      if (rawDist > 0) {
        if (avgSpeed != null && avgSpeed > 0 && resolvedMoving > 0) {
          final estimatedMeters = avgSpeed * resolvedMoving;
          if ((rawDist * 1000 - estimatedMeters).abs() <
              (rawDist - estimatedMeters).abs()) {
            distMeters = rawDist * 1000;
          }
        } else if (rawDist < 400) {
          distMeters = rawDist * 1000;
        }
      }

      imported.add(
        ActivityRecord(
          id: id,
          date: date,
          type: type,
          title: title,
          distanceMeters: distMeters,
          movingTimeSeconds: resolvedMoving,
          elapsedTimeSeconds: elapsed > 0 ? elapsed : resolvedMoving,
          averageSpeedMps: avgSpeed,
          elevationGainMeters: _toDouble(cell(row, elevCol)),
          averageHeartrate: _toDoubleOrNull(cell(row, avgHrCol)),
          maxHeartrate: _toDoubleOrNull(cell(row, maxHrCol)),
          averageCadence: _toDoubleOrNull(cell(row, cadenceCol)),
          gearName: cell(row, gearCol).isNotEmpty ? cell(row, gearCol) : null,
          deviceName:
              cell(row, deviceCol).isNotEmpty ? cell(row, deviceCol) : null,
          description: cell(row, descCol).isNotEmpty ? cell(row, descCol) : null,
          calories: _toDoubleOrNull(cell(row, calCol)),
          source: 'csv',
        ),
      );
    }

    if (imported.isEmpty) {
      throw Exception('CSV 內沒有可解析的運動資料列。');
    }

    return mergeAndSaveActivities(imported);
  }

  static List<List<String>> _parseCsvRows(String input) {
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final currentField = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < input.length; i++) {
      final char = input[i];
      if (inQuotes) {
        if (char == '"') {
          if (i + 1 < input.length && input[i + 1] == '"') {
            currentField.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          currentField.write(char);
        }
      } else {
        if (char == '"') {
          inQuotes = true;
        } else if (char == ',') {
          currentRow.add(currentField.toString());
          currentField.clear();
        } else if (char == '\r') {
          if (i + 1 < input.length && input[i + 1] == '\n') {
            i++;
          }
          currentRow.add(currentField.toString());
          currentField.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else if (char == '\n') {
          currentRow.add(currentField.toString());
          currentField.clear();
          rows.add(currentRow);
          currentRow = <String>[];
        } else {
          currentField.write(char);
        }
      }
    }

    if (currentField.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(currentField.toString());
      rows.add(currentRow);
    }
    return rows;
  }

  static DateTime? _parseFlexibleDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final iso = DateTime.tryParse(trimmed);
    if (iso != null) return iso.toLocal();

    const formats = [
      'MMM d, yyyy, h:mm:ss a',
      'MMM d, yyyy, HH:mm:ss',
      'yyyy/MM/dd HH:mm:ss',
      'yyyy-MM-dd HH:mm:ss',
      'yyyy/MM/dd',
      'yyyy-MM-dd',
    ];
    for (final pattern in formats) {
      try {
        return DateFormat(pattern, 'en_US').parseLoose(trimmed);
      } catch (_) {}
    }
    return null;
  }

  static int _parseDurationSeconds(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    final numeric = double.tryParse(trimmed);
    if (numeric != null) return numeric.round();

    final parts = trimmed.split(':').map(int.tryParse).toList();
    if (parts.any((p) => p == null)) return 0;
    if (parts.length == 3) {
      return parts[0]! * 3600 + parts[1]! * 60 + parts[2]!;
    }
    if (parts.length == 2) {
      return parts[0]! * 60 + parts[1]!;
    }
    return 0;
  }

  static double _toDouble(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.toDouble();
    final cleaned = value.toString().replaceAll(',', '').trim();
    return double.tryParse(cleaned) ?? 0;
  }

  static double? _toDoubleOrNull(dynamic value) {
    if (value == null) return null;
    final str = value.toString().replaceAll(',', '').trim();
    if (str.isEmpty) return null;
    return double.tryParse(str);
  }

  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is num) return value.round();
    return int.tryParse(value.toString().trim()) ?? 0;
  }
}

class StravaConnectionStatus {
  final bool hasOAuthToken;
  final bool hasWebCookie;
  final String? athleteName;
  final String? syncMode;
  final DateTime? lastSyncAt;
  final int cachedCount;
  final String clientId;
  final String clientSecret;

  const StravaConnectionStatus({
    required this.hasOAuthToken,
    required this.hasWebCookie,
    this.athleteName,
    this.syncMode,
    this.lastSyncAt,
    required this.cachedCount,
    required this.clientId,
    required this.clientSecret,
  });

  bool get isConnected => hasOAuthToken || hasWebCookie;

  String get modeDisplayLabel {
    if (hasOAuthToken && hasWebCookie) return 'OAuth 2.0 + 網頁 Cookie 雙軌已連線';
    if (hasOAuthToken) return 'Strava OAuth 2.0 已連線';
    if (hasWebCookie) return 'Strava 網頁 Cookie 已連線';
    return '尚未連線';
  }
}

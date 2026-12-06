import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/activity_record.dart';

class StravaService {
  static const String _cacheKey = 'cached_activities_v2';
  static const String _cookieKey = 'strava_session_cookie';
  static const String _tokenKey = 'strava_oauth_token';

  static Future<void> saveWebSessionCookie(String cookie) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cookieKey, cookie.trim());
  }

  static String _extractRawType(Map m) {
    return [
      m['sport_type'],
      m['type'],
      m['display_type'],
      m['activity_type_display_name'],
    ].where((e) => e != null && e.toString().trim().isNotEmpty).join(' ');
  }

  static Future<int> importFromStravaWebPayload(dynamic payload) async {
    if (payload == null) return 0;
    dynamic decoded = payload;
    if (decoded is String) {
      final trimmed = decoded.trim();
      if (trimmed.isEmpty) return 0;
      decoded = jsonDecode(trimmed);
      if (decoded is String) {
        decoded = jsonDecode(decoded);
      }
    }

    List<dynamic> models = [];
    if (decoded is Map) {
      if (decoded['cookie'] is String && (decoded['cookie'] as String).isNotEmpty) {
        await saveWebSessionCookie(decoded['cookie'] as String);
      }
      if (decoded['models'] is List) {
        models = decoded['models'] as List;
      }
    } else if (decoded is List) {
      models = decoded;
    }

    final parsed = <ActivityRecord>[];
    for (final m in models) {
      if (m is! Map) continue;
      final id = (m['id'] as num?)?.toInt() ?? 0;
      if (id == 0) continue;
      final rawDist = (m['distance_raw'] as num?)?.toDouble() ?? 0.0;
      final distKm = rawDist > 500 ? rawDist / 1000.0 : rawDist;
      final timeMin = ((m['moving_time_raw'] as num?)?.toDouble() ?? 0.0) / 60.0;
      final name = (m['name'] ?? '運動紀錄').toString();
      final type = ActivityRecord.normalizeType(_extractRawType(m), name, distKm, timeMin);
      final rawDate = (m['start_date_local_raw'] ?? m['start_time'] ?? '').toString();

      parsed.add(ActivityRecord(
        id: id,
        date: _normalizeDate(rawDate),
        type: type,
        name: name,
        distKm: double.parse(distKm.toStringAsFixed(2)),
        timeMin: double.parse(timeMin.toStringAsFixed(1)),
        paceOrSpeed: _formatPaceOrSpeed(type, distKm, timeMin),
        elevGain: ActivityRecord.cleanElevGain((m['elevation_gain'] ?? '').toString()),
      ));
    }

    for (int i = 0; i < parsed.length && i < 12; i++) {
      parsed[i] = await enrichActivityDetail(parsed[i]);
    }

    if (parsed.isNotEmpty) {
      await saveActivities(parsed);
    }
    return parsed.length;
  }

  static Future<List<ActivityRecord>> loadCachedActivities() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      final records = list.map((e) => ActivityRecord.fromJson(e as Map<String, dynamic>)).toList();
      records.sort((a, b) => b.date.compareTo(a.date));
      return records;
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveActivities(List<ActivityRecord> newRecords) async {
    final existing = await loadCachedActivities();
    final map = <int, ActivityRecord>{for (final r in existing) r.id: r};
    for (final r in newRecords) {
      final old = map[r.id];
      if (old != null) {
        final cleanDesc = ActivityRecord.cleanDescription(r.description);
        final oldCleanDesc = ActivityRecord.cleanDescription(old.description);
        map[r.id] = r.copyWith(
          date: r.date.isNotEmpty ? r.date : old.date,
          type: r.type,
          paceOrSpeed: r.paceOrSpeed,
          elevGain: r.elevGain.isNotEmpty ? r.elevGain : old.elevGain,
          avgHr: r.avgHr.isNotEmpty ? r.avgHr : old.avgHr,
          maxHr: r.maxHr.isNotEmpty ? r.maxHr : old.maxHr,
          cadence: r.cadence.isNotEmpty ? r.cadence : old.cadence,
          gearName: r.gearName.isNotEmpty ? r.gearName : old.gearName,
          deviceName: r.deviceName.isNotEmpty ? r.deviceName : old.deviceName,
          description: cleanDesc.isNotEmpty ? cleanDesc : oldCleanDesc,
          latLngPoints: r.latLngPoints.isNotEmpty ? r.latLngPoints : old.latLngPoints,
        );
      } else {
        map[r.id] = r;
      }
    }
    final merged = map.values.toList()..sort((a, b) => b.date.compareTo(a.date));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(merged.map((e) => e.toJson()).toList()));
  }

  static Future<String> syncActivities({int days = 30}) async {
    final prefs = await SharedPreferences.getInstance();
    final cookie = prefs.getString(_cookieKey) ?? '';
    final token = prefs.getString(_tokenKey) ?? '';

    if (cookie.isEmpty && token.isEmpty) {
      throw Exception('尚未登入 Strava，請先至「我」開啟 Strava 網頁登入');
    }

    final cutoff = DateTime.now().subtract(Duration(days: days + 1));
    final cutoffStr =
        '${cutoff.year}-${cutoff.month.toString().padLeft(2, '0')}-${cutoff.day.toString().padLeft(2, '0')}';
    final maxPages = days <= 35 ? 4 : (days <= 190 ? 15 : 30);
    final fetched = <ActivityRecord>[];

    if (token.isNotEmpty) {
      final afterEpoch = cutoff.millisecondsSinceEpoch ~/ 1000;
      for (int p = 1; p <= maxPages; p++) {
        final res = await http.get(
          Uri.parse('https://www.strava.com/api/v3/athlete/activities?after=$afterEpoch&page=$p&per_page=100'),
          headers: {'Authorization': 'Bearer $token'},
        );
        if (res.statusCode == 401 || res.statusCode == 403) {
          throw Exception('Strava 授權已過期 (HTTP ${res.statusCode})，請至「我」重新登入');
        }
        if (res.statusCode != 200) {
          if (p == 1) throw Exception('Strava API 連線失敗 (HTTP ${res.statusCode})');
          break;
        }
        final list = jsonDecode(res.body) as List;
        if (list.isEmpty) break;
        for (final item in list) {
          final id = (item['id'] as num).toInt();
          final distKm = ((item['distance'] as num?)?.toDouble() ?? 0) / 1000.0;
          final movingSec = (item['moving_time'] as num?)?.toDouble() ?? 0;
          final timeMin = movingSec / 60.0;
          final name = (item['name'] ?? 'Strava 運動').toString();
          final type = ActivityRecord.normalizeType(_extractRawType(item as Map), name, distKm, timeMin);
          final dateStr = (item['start_date_local'] ?? '').toString().split('T').first;
          final summaryPoly = item['map']?['summary_polyline']?.toString() ?? '';
          final pts = summaryPoly.isNotEmpty ? decodePolyline(summaryPoly) : <List<double>>[];
          final avgHr = item['average_heartrate'] != null ? '${(item['average_heartrate'] as num).round()} bpm' : '';
          final maxHr = item['max_heartrate'] != null ? '${(item['max_heartrate'] as num).round()} bpm' : '';
          final elev = item['total_elevation_gain'] != null ? '${(item['total_elevation_gain'] as num).round()} m' : '';

          fetched.add(ActivityRecord(
            id: id,
            date: dateStr,
            type: type,
            name: name,
            distKm: double.parse(distKm.toStringAsFixed(2)),
            timeMin: double.parse(timeMin.toStringAsFixed(1)),
            paceOrSpeed: _formatPaceOrSpeed(type, distKm, timeMin),
            elevGain: elev,
            avgHr: avgHr,
            maxHr: maxHr,
            latLngPoints: pts,
          ));
        }
      }
    } else {
      for (int p = 1; p <= maxPages; p++) {
        final res = await http.get(
          Uri.parse('https://www.strava.com/athlete/training_activities?page=$p&per_page=50'),
          headers: {
            'Cookie': cookie,
            'X-Requested-With': 'XMLHttpRequest',
            'Accept': 'application/json',
          },
        );
        if (res.statusCode == 401 || res.statusCode == 403) {
          throw Exception('Strava 登入已過期 (HTTP ${res.statusCode})，請至「我」重新登入');
        }
        if (res.statusCode != 200) {
          if (p == 1) throw Exception('Strava 連線失敗 (HTTP ${res.statusCode})，請重新登入');
          break;
        }
        final data = jsonDecode(res.body);
        final models = (data['models'] as List?) ?? [];
        if (models.isEmpty) break;
        bool reachedOlder = false;
        for (final m in models) {
          if (m is! Map) continue;
          final id = (m['id'] as num).toInt();
          final rawDist = (m['distance_raw'] as num?)?.toDouble() ?? 0.0;
          final distKm = rawDist > 500 ? rawDist / 1000.0 : rawDist;
          final timeMin = ((m['moving_time_raw'] as num?)?.toDouble() ?? 0.0) / 60.0;
          final name = (m['name'] ?? '運動紀錄').toString();
          final type = ActivityRecord.normalizeType(_extractRawType(m), name, distKm, timeMin);
          final rawDate = (m['start_date_local_raw'] ?? m['start_time'] ?? '').toString();
          final dateStr = _normalizeDate(rawDate);

          if (dateStr.compareTo(cutoffStr) < 0) {
            reachedOlder = true;
            continue;
          }

          fetched.add(ActivityRecord(
            id: id,
            date: dateStr,
            type: type,
            name: name,
            distKm: double.parse(distKm.toStringAsFixed(2)),
            timeMin: double.parse(timeMin.toStringAsFixed(1)),
            paceOrSpeed: _formatPaceOrSpeed(type, distKm, timeMin),
            elevGain: ActivityRecord.cleanElevGain((m['elevation_gain'] ?? '').toString()),
          ));
        }
        if (reachedOlder) break;
      }
    }

    for (int i = 0; i < fetched.length && i < 12; i++) {
      if (fetched[i].latLngPoints.isEmpty || fetched[i].avgHr.isEmpty) {
        fetched[i] = await enrichActivityDetail(fetched[i]);
      }
    }

    await saveActivities(fetched);
    final label = days <= 35 ? '近 1 個月' : (days <= 190 ? '近半年' : '近 1 年');
    return '已同步 $label共 ${fetched.length} 筆運動紀錄';
  }

  static Future<ActivityRecord> enrichActivityDetail(ActivityRecord record) async {
    final prefs = await SharedPreferences.getInstance();
    final cookie = prefs.getString(_cookieKey) ?? '';
    final token = prefs.getString(_tokenKey) ?? '';
    var updated = record;

    try {
      if (token.isNotEmpty) {
        final detailRes = await http.get(
          Uri.parse('https://www.strava.com/api/v3/activities/${record.id}'),
          headers: {'Authorization': 'Bearer $token'},
        );
        if (detailRes.statusCode == 200) {
          final d = jsonDecode(detailRes.body);
          final poly = d['map']?['polyline']?.toString() ?? d['map']?['summary_polyline']?.toString() ?? '';
          updated = updated.copyWith(
            avgHr: d['average_heartrate'] != null ? '${(d['average_heartrate'] as num).round()} bpm' : updated.avgHr,
            maxHr: d['max_heartrate'] != null ? '${(d['max_heartrate'] as num).round()} bpm' : updated.maxHr,
            cadence: d['average_cadence'] != null
                ? '${((d['average_cadence'] as num) * (record.isRun ? 2 : 1)).round()} ${record.isRun ? "spm" : "rpm"}'
                : updated.cadence,
            gearName: d['gear']?['name']?.toString() ?? updated.gearName,
            deviceName: d['device_name']?.toString() ?? updated.deviceName,
            description: ActivityRecord.cleanDescription(d['description']?.toString() ?? updated.description),
            latLngPoints: poly.isNotEmpty ? decodePolyline(poly) : updated.latLngPoints,
          );
        }
      } else if (cookie.isNotEmpty) {
        final streamRes = await http.get(
          Uri.parse('https://www.strava.com/activities/${record.id}/streams?stream_types[]=latlng'),
          headers: {'Cookie': cookie, 'X-Requested-With': 'XMLHttpRequest'},
        );
        if (streamRes.statusCode == 200) {
          final sJson = jsonDecode(streamRes.body);
          final rawLatLng = (sJson['latlng'] as List?) ?? [];
          final pts = rawLatLng
              .whereType<List>()
              .where((e) => e.length >= 2)
              .map((e) => [(e[0] as num).toDouble(), (e[1] as num).toDouble()])
              .toList();
          if (pts.isNotEmpty) {
            updated = updated.copyWith(latLngPoints: pts);
          }
        }

        final pageRes = await http.get(
          Uri.parse('https://www.strava.com/activities/${record.id}'),
          headers: {'Cookie': cookie},
        );
        if (pageRes.statusCode == 200) {
          final html = pageRes.body;
          final hrMatch = RegExp(r'"average_heartrate"\s*:\s*([0-9.]+)').firstMatch(html) ??
              RegExp(r'Heart Rate.*?<strong>\s*([0-9]+)\s*<', dotAll: true).firstMatch(html);
          final maxHrMatch = RegExp(r'"max_heartrate"\s*:\s*([0-9.]+)').firstMatch(html);
          final cadMatch = RegExp(r'"average_cadence"\s*:\s*([0-9.]+)').firstMatch(html);
          final gearMatch = RegExp(r'"gear_name"\s*:\s*"([^"]+)"').firstMatch(html);
          final devMatch = RegExp(r'"device_name"\s*:\s*"([^"]+)"').firstMatch(html);
          final descMatch = RegExp(r'"description"\s*:\s*"([^"]*)"').firstMatch(html);
          final polyMatch = RegExp(r'"(?:summary_)?polyline"\s*:\s*"([^"]+)"').firstMatch(html);

          List<List<double>> fallbackPts = updated.latLngPoints;
          if (fallbackPts.isEmpty && polyMatch != null) {
            try {
              final rawPoly = jsonDecode('"${polyMatch.group(1)!}"').toString();
              final decoded = decodePolyline(rawPoly);
              if (decoded.length >= 2) fallbackPts = decoded;
            } catch (_) {}
          }

          String cadStr = updated.cadence;
          if (cadMatch != null) {
            final rawCad = double.parse(cadMatch.group(1)!);
            final val = (rawCad * (record.isRun ? 2 : 1)).round();
            cadStr = '$val ${record.isRun ? "spm" : "rpm"}';
          }

          final parsedDesc = ActivityRecord.cleanDescription(descMatch?.group(1) ?? '');

          updated = updated.copyWith(
            avgHr: hrMatch != null ? '${double.parse(hrMatch.group(1)!).round()} bpm' : updated.avgHr,
            maxHr: maxHrMatch != null ? '${double.parse(maxHrMatch.group(1)!).round()} bpm' : updated.maxHr,
            cadence: cadStr,
            gearName: gearMatch?.group(1) ?? updated.gearName,
            deviceName: devMatch?.group(1) ?? updated.deviceName,
            description: parsedDesc.isNotEmpty ? parsedDesc : updated.description,
            latLngPoints: fallbackPts,
          );
        }
      }
      await saveActivities([updated]);
    } catch (_) {}

    return updated;
  }

  static String _formatPaceOrSpeed(String type, double distKm, double timeMin) {
    if (distKm <= 0 || timeMin <= 0) return '--';
    final isRide = type == 'Ride' || type.toLowerCase().contains('ride') || type.contains('自行車') || type.contains('單車') || type.contains('騎');
    if (!isRide) {
      final paceDec = timeMin / distKm;
      final mins = paceDec.floor();
      final secs = ((paceDec - mins) * 60).round();
      return "$mins'${secs.toString().padLeft(2, '0')}\"/km";
    } else {
      final speed = distKm / (timeMin / 60.0);
      return '${speed.toStringAsFixed(1)} km/h';
    }
  }

  static String _normalizeDate(String raw) {
    final iso = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(raw);
    if (iso != null) return iso.group(1)!;
    final epoch = int.tryParse(raw);
    if (epoch != null) {
      final dt = DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true);
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  static List<List<double>> decodePolyline(String encoded) {
    final List<List<double>> poly = [];
    int index = 0, len = encoded.length;
    int lat = 0, lng = 0;
    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlat = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lat += dlat;
      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      int dlng = ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      lng += dlng;
      poly.add([lat / 1E5, lng / 1E5]);
    }
    return poly;
  }
}
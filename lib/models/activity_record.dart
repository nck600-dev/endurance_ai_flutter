import 'dart:convert';
import 'package:latlong2/latlong.dart';

/// 單筆運動紀錄資料模型。
class ActivityRecord {
  final String id;
  final DateTime date;
  final String type;
  final String title;
  final double distanceMeters;
  final int movingTimeSeconds;
  final int elapsedTimeSeconds;
  final double? averageSpeedMps;
  final double elevationGainMeters;
  final double? averageHeartrate;
  final double? maxHeartrate;
  final double? averageCadence;
  final String? gearName;
  final String? deviceName;
  final String? description;
  final double? calories;
  final String? summaryPolyline;
  final List<LatLng> routePoints;
  final String source;

  const ActivityRecord({
    required this.id,
    required this.date,
    required this.type,
    required this.title,
    required this.distanceMeters,
    required this.movingTimeSeconds,
    int? elapsedTimeSeconds,
    this.averageSpeedMps,
    this.elevationGainMeters = 0,
    this.averageHeartrate,
    this.maxHeartrate,
    this.averageCadence,
    this.gearName,
    this.deviceName,
    this.description,
    this.calories,
    this.summaryPolyline,
    this.routePoints = const [],
    this.source = 'strava',
  }) : elapsedTimeSeconds = elapsedTimeSeconds ?? movingTimeSeconds;

  double get distanceKm => distanceMeters / 1000.0;

  bool get isRun {
    final normalized = type.toLowerCase();
    return normalized.contains('run') || normalized == '跑步';
  }

  bool get isRide {
    final normalized = type.toLowerCase();
    return normalized.contains('ride') ||
        normalized.contains('cycling') ||
        normalized.contains('bike') ||
        normalized == '騎乘' ||
        normalized == '單車';
  }

  String get typeDisplayName {
    final normalized = type.toLowerCase();
    if (normalized.contains('trail')) return '越野跑';
    if (normalized.contains('run') || normalized == '跑步') return '跑步';
    if (normalized.contains('virtualride')) return '室內騎乘';
    if (normalized.contains('ebike')) return '電輔單車';
    if (normalized.contains('ride') ||
        normalized.contains('cycling') ||
        normalized == '單車') {
      return '單車騎乘';
    }
    if (normalized.contains('walk')) return '健走';
    if (normalized.contains('hike')) return '登山健行';
    if (normalized.contains('swim')) return '游泳';
    if (normalized.contains('weight') || normalized.contains('workout')) {
      return '肌力訓練';
    }
    return type;
  }

  double get effectiveSpeedMps {
    if (averageSpeedMps != null && averageSpeedMps! > 0) {
      return averageSpeedMps!;
    }
    if (movingTimeSeconds > 0 && distanceMeters > 0) {
      return distanceMeters / movingTimeSeconds;
    }
    return 0;
  }

  /// 依運動類型回傳配速（min/km）或均速（km/h）。
  String get formattedPaceOrSpeed {
    final mps = effectiveSpeedMps;
    if (mps <= 0) return '--';

    if (isRide) {
      final kmh = mps * 3.6;
      return '${kmh.toStringAsFixed(1)} km/h';
    }

    final secPerKm = 1000.0 / mps;
    final mins = secPerKm ~/ 60;
    final secs = (secPerKm % 60).round();
    if (secs == 60) {
      return "${mins + 1}'00\"/km";
    }
    return "$mins'${secs.toString().padLeft(2, '0')}\"/km";
  }

  String get paceLabel => isRide ? '平均時速' : '平均配速';

  String get formattedDuration {
    final total = movingTimeSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String get formattedCadence {
    if (averageCadence == null || averageCadence! <= 0) return '--';
    if (isRide) {
      return '${averageCadence!.round()} rpm';
    }
    // Strava API 跑步步頻通常為單腳頻率（約 80~95），轉為雙腳步頻 spm
    final spm = averageCadence! < 120
        ? (averageCadence! * 2).round()
        : averageCadence!.round();
    return '$spm spm';
  }

  ActivityRecord copyWith({
    String? id,
    DateTime? date,
    String? type,
    String? title,
    double? distanceMeters,
    int? movingTimeSeconds,
    int? elapsedTimeSeconds,
    double? averageSpeedMps,
    double? elevationGainMeters,
    double? averageHeartrate,
    double? maxHeartrate,
    double? averageCadence,
    String? gearName,
    String? deviceName,
    String? description,
    double? calories,
    String? summaryPolyline,
    List<LatLng>? routePoints,
    String? source,
  }) {
    return ActivityRecord(
      id: id ?? this.id,
      date: date ?? this.date,
      type: type ?? this.type,
      title: title ?? this.title,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      movingTimeSeconds: movingTimeSeconds ?? this.movingTimeSeconds,
      elapsedTimeSeconds: elapsedTimeSeconds ?? this.elapsedTimeSeconds,
      averageSpeedMps: averageSpeedMps ?? this.averageSpeedMps,
      elevationGainMeters: elevationGainMeters ?? this.elevationGainMeters,
      averageHeartrate: averageHeartrate ?? this.averageHeartrate,
      maxHeartrate: maxHeartrate ?? this.maxHeartrate,
      averageCadence: averageCadence ?? this.averageCadence,
      gearName: gearName ?? this.gearName,
      deviceName: deviceName ?? this.deviceName,
      description: description ?? this.description,
      calories: calories ?? this.calories,
      summaryPolyline: summaryPolyline ?? this.summaryPolyline,
      routePoints: routePoints ?? this.routePoints,
      source: source ?? this.source,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'date': date.toIso8601String(),
      'type': type,
      'title': title,
      'distanceMeters': distanceMeters,
      'movingTimeSeconds': movingTimeSeconds,
      'elapsedTimeSeconds': elapsedTimeSeconds,
      'averageSpeedMps': averageSpeedMps,
      'elevationGainMeters': elevationGainMeters,
      'averageHeartrate': averageHeartrate,
      'maxHeartrate': maxHeartrate,
      'averageCadence': averageCadence,
      'gearName': gearName,
      'deviceName': deviceName,
      'description': description,
      'calories': calories,
      'summaryPolyline': summaryPolyline,
      'routePoints': routePoints
          .map((p) => [p.latitude, p.longitude])
          .toList(growable: false),
      'source': source,
    };
  }

  factory ActivityRecord.fromJson(Map<String, dynamic> json) {
    final rawPoints = json['routePoints'] as List<dynamic>? ?? const [];
    final points = <LatLng>[];
    for (final item in rawPoints) {
      if (item is List && item.length >= 2) {
        final lat = (item[0] as num?)?.toDouble();
        final lng = (item[1] as num?)?.toDouble();
        if (lat != null && lng != null) {
          points.add(LatLng(lat, lng));
        }
      }
    }
    final polyline = json['summaryPolyline'] as String?;
    final resolvedPoints = points.isNotEmpty
        ? points
        : (polyline != null && polyline.isNotEmpty
            ? decodePolyline(polyline)
            : const <LatLng>[]);

    return ActivityRecord(
      id: json['id'].toString(),
      date: DateTime.tryParse(json['date']?.toString() ?? '') ?? DateTime.now(),
      type: json['type']?.toString() ?? 'Run',
      title: json['title']?.toString() ?? '未命名運動',
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble() ?? 0,
      movingTimeSeconds: (json['movingTimeSeconds'] as num?)?.toInt() ?? 0,
      elapsedTimeSeconds: (json['elapsedTimeSeconds'] as num?)?.toInt(),
      averageSpeedMps: (json['averageSpeedMps'] as num?)?.toDouble(),
      elevationGainMeters:
          (json['elevationGainMeters'] as num?)?.toDouble() ?? 0,
      averageHeartrate: (json['averageHeartrate'] as num?)?.toDouble(),
      maxHeartrate: (json['maxHeartrate'] as num?)?.toDouble(),
      averageCadence: (json['averageCadence'] as num?)?.toDouble(),
      gearName: json['gearName'] as String?,
      deviceName: json['deviceName'] as String?,
      description: json['description'] as String?,
      calories: (json['calories'] as num?)?.toDouble(),
      summaryPolyline: polyline,
      routePoints: resolvedPoints,
      source: json['source']?.toString() ?? 'strava',
    );
  }

  /// 解析 Strava REST API v3 的活動物件。
  factory ActivityRecord.fromStravaJson(Map<String, dynamic> json) {
    final mapObj = json['map'] as Map<String, dynamic>?;
    final fullPoly = mapObj?['polyline'] as String?;
    final summaryPoly = mapObj?['summary_polyline'] as String?;
    final polyline =
        (fullPoly != null && fullPoly.isNotEmpty) ? fullPoly : summaryPoly;

    final gearObj = json['gear'] as Map<String, dynamic>?;
    final gearName =
        gearObj?['name']?.toString() ?? json['gear_id']?.toString();

    final parsedDate = DateTime.tryParse(
          json['start_date_local']?.toString() ??
              json['start_date']?.toString() ??
              '',
        ) ??
        DateTime.now();

    return ActivityRecord(
      id: json['id'].toString(),
      date: parsedDate,
      type: (json['sport_type'] ?? json['type'] ?? 'Run').toString(),
      title: json['name']?.toString() ?? 'Strava 運動紀錄',
      distanceMeters: (json['distance'] as num?)?.toDouble() ?? 0,
      movingTimeSeconds: (json['moving_time'] as num?)?.toInt() ?? 0,
      elapsedTimeSeconds: (json['elapsed_time'] as num?)?.toInt(),
      averageSpeedMps: (json['average_speed'] as num?)?.toDouble(),
      elevationGainMeters:
          (json['total_elevation_gain'] as num?)?.toDouble() ?? 0,
      averageHeartrate: (json['average_heartrate'] as num?)?.toDouble(),
      maxHeartrate: (json['max_heartrate'] as num?)?.toDouble(),
      averageCadence: (json['average_cadence'] as num?)?.toDouble(),
      gearName: gearName,
      deviceName: json['device_name']?.toString(),
      description: json['description']?.toString(),
      calories: (json['calories'] as num?)?.toDouble(),
      summaryPolyline: polyline,
      routePoints: polyline != null && polyline.isNotEmpty
          ? decodePolyline(polyline)
          : const [],
      source: 'strava_api',
    );
  }

  /// 解析 Google / Strava Encoded Polyline 字串為 LatLng 座標陣列。
  static List<LatLng> decodePolyline(String encoded) {
    final points = <LatLng>[];
    int index = 0;
    final len = encoded.length;
    int lat = 0;
    int lng = 0;

    while (index < len) {
      int shift = 0;
      int result = 0;
      int b;
      do {
        if (index >= len) return points;
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        if (index >= len) return points;
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dlng;

      points.add(LatLng(lat / 1e5, lng / 1e5));
    }

    return points;
  }

  static String encodeList(List<ActivityRecord> records) {
    return jsonEncode(records.map((e) => e.toJson()).toList(growable: false));
  }

  static List<ActivityRecord> decodeList(String rawJson) {
    final list = jsonDecode(rawJson) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(ActivityRecord.fromJson)
        .toList();
  }
}

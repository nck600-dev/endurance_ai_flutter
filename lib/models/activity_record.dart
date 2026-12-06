class ActivityRecord {
  final int id;
  final String date;
  final String type;
  final String name;
  final double distKm;
  final double timeMin;
  final String paceOrSpeed;
  final String elevGain;
  final String avgHr;
  final String maxHr;
  final String cadence;
  final String calories;
  final String gearName;
  final String deviceName;
  final String description;
  final List<List<double>> latLngPoints;
  final List<int> hrSeries;

  ActivityRecord({
    required this.id,
    required this.date,
    required this.type,
    required this.name,
    required this.distKm,
    required this.timeMin,
    required this.paceOrSpeed,
    this.elevGain = '',
    this.avgHr = '',
    this.maxHr = '',
    this.cadence = '',
    this.calories = '',
    this.gearName = '',
    this.deviceName = '',
    this.description = '',
    this.latLngPoints = const [],
    this.hrSeries = const [],
  });

  static String cleanDescription(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('Strava connects millions of runners')) return '';
    return trimmed;
  }

  static String cleanElevGain(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (RegExp(r'^\d+(\.\d+)?$').hasMatch(trimmed)) {
      return '$trimmed m';
    }
    return trimmed;
  }

  static String normalizeType(String rawType, String name, double distKm, double timeMin) {
    final t = rawType.toLowerCase();
    final n = name.toLowerCase();
    const rideKeys = ['ride', 'cycl', 'bike', '自行車', '單車', '騎車', '公路車', '登山車', '礫石車'];
    if (rideKeys.any((k) => t.contains(k))) return 'Ride';
    const nameRideKeys = ['ride', 'cycling', 'bike', 'zwift', 'gravel', 'mtb', '騎', '單車', '自行車', '公路車', '百k', 'tcr', '西濱'];
    if (nameRideKeys.any((k) => n.contains(k))) return 'Ride';
    if (t.trim() == 'run' && distKm >= 3.0 && timeMin > 0) {
      final speedKmh = distKm / (timeMin / 60.0);
      if (speedKmh >= 18.0) return 'Ride';
    }
    if (t.contains('run') || t.contains('jog') || t.contains('跑') || t.contains('馬拉松')) {
      return 'Run';
    }
    return rawType.isEmpty ? 'Run' : rawType;
  }

  bool get isRide {
    final t = type.toLowerCase();
    return t.contains('ride') || t.contains('cycl') || t.contains('bike') ||
        t.contains('自行車') || t.contains('單車') || t.contains('騎');
  }

  bool get isRun => !isRide && (type.toLowerCase().contains('run') || type.contains('跑'));

  ActivityRecord copyWith({
    String? date,
    String? type,
    String? paceOrSpeed,
    String? elevGain,
    String? avgHr,
    String? maxHr,
    String? cadence,
    String? calories,
    String? gearName,
    String? deviceName,
    String? description,
    List<List<double>>? latLngPoints,
    List<int>? hrSeries,
  }) {
    return ActivityRecord(
      id: id,
      date: date ?? this.date,
      type: type ?? this.type,
      name: name,
      distKm: distKm,
      timeMin: timeMin,
      paceOrSpeed: paceOrSpeed ?? this.paceOrSpeed,
      elevGain: cleanElevGain(elevGain ?? this.elevGain),
      avgHr: avgHr ?? this.avgHr,
      maxHr: maxHr ?? this.maxHr,
      cadence: cadence ?? this.cadence,
      calories: calories ?? this.calories,
      gearName: gearName ?? this.gearName,
      deviceName: deviceName ?? this.deviceName,
      description: cleanDescription(description ?? this.description),
      latLngPoints: latLngPoints ?? this.latLngPoints,
      hrSeries: hrSeries ?? this.hrSeries,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'type': type,
        'name': name,
        'distKm': distKm,
        'timeMin': timeMin,
        'paceOrSpeed': paceOrSpeed,
        'elevGain': cleanElevGain(elevGain),
        'avgHr': avgHr,
        'maxHr': maxHr,
        'cadence': cadence,
        'calories': calories,
        'gearName': gearName,
        'deviceName': deviceName,
        'description': cleanDescription(description),
        'latLngPoints': latLngPoints,
        'hrSeries': hrSeries,
      };

  factory ActivityRecord.fromJson(Map<String, dynamic> json) {
    final rawPts = (json['latLngPoints'] as List?) ?? [];
    final pts = rawPts
        .whereType<List>()
        .where((e) => e.length >= 2)
        .map((e) => [(e[0] as num).toDouble(), (e[1] as num).toDouble()])
        .toList();
    final rawHr = (json['hrSeries'] as List?) ?? [];
    final hrs = rawHr.whereType<num>().map((e) => e.toInt()).toList();
    final distKm = (json['distKm'] as num?)?.toDouble() ?? 0.0;
    final timeMin = (json['timeMin'] as num?)?.toDouble() ?? 0.0;
    final name = (json['name'] ?? '未命名運動').toString();
    final fixedType = normalizeType((json['type'] ?? '').toString(), name, distKm, timeMin);
    var pace = (json['paceOrSpeed'] ?? '--').toString();
    if (fixedType == 'Ride' && pace.contains('/km') && distKm > 0 && timeMin > 0) {
      pace = '${(distKm / (timeMin / 60.0)).toStringAsFixed(1)} km/h';
    }
    return ActivityRecord(
      id: (json['id'] as num?)?.toInt() ?? 0,
      date: (json['date'] ?? '').toString(),
      type: fixedType,
      name: name,
      distKm: distKm,
      timeMin: timeMin,
      paceOrSpeed: pace,
      elevGain: cleanElevGain((json['elevGain'] ?? '').toString()),
      avgHr: (json['avgHr'] ?? '').toString(),
      maxHr: (json['maxHr'] ?? '').toString(),
      cadence: (json['cadence'] ?? '').toString(),
      calories: (json['calories'] ?? '').toString(),
      gearName: (json['gearName'] ?? '').toString(),
      deviceName: (json['deviceName'] ?? '').toString(),
      description: cleanDescription((json['description'] ?? '').toString()),
      latLngPoints: pts,
      hrSeries: hrs,
    );
  }
}
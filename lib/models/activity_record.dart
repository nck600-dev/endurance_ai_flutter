class ActivityRecord {
  final int id;
  final String date; // YYYY-MM-DD
  final String type; // Run, TrailRun, Ride, etc.
  final String name;
  final double distKm;
  final double timeMin;
  final String paceOrSpeed;
  final String elevGain;
  final String avgHr;
  final String maxHr;
  final String cadence;
  final String gearName;
  final String deviceName;
  final String description;
  final List<List<double>> latLngPoints;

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
    this.gearName = '',
    this.deviceName = '',
    this.description = '',
    this.latLngPoints = const [],
  });

  bool get isRun {
    final t = type.toLowerCase();
    return t.contains('run') || t.contains('跑');
  }

  bool get isRide {
    final t = type.toLowerCase();
    return t.contains('ride') || t.contains('cycl') || t.contains('騎') || t.contains('單車');
  }

  ActivityRecord copyWith({
    String? elevGain,
    String? avgHr,
    String? maxHr,
    String? cadence,
    String? gearName,
    String? deviceName,
    String? description,
    List<List<double>>? latLngPoints,
  }) {
    return ActivityRecord(
      id: id,
      date: date,
      type: type,
      name: name,
      distKm: distKm,
      timeMin: timeMin,
      paceOrSpeed: paceOrSpeed,
      elevGain: elevGain ?? this.elevGain,
      avgHr: avgHr ?? this.avgHr,
      maxHr: maxHr ?? this.maxHr,
      cadence: cadence ?? this.cadence,
      gearName: gearName ?? this.gearName,
      deviceName: deviceName ?? this.deviceName,
      description: description ?? this.description,
      latLngPoints: latLngPoints ?? this.latLngPoints,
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
        'elevGain': elevGain,
        'avgHr': avgHr,
        'maxHr': maxHr,
        'cadence': cadence,
        'gearName': gearName,
        'deviceName': deviceName,
        'description': description,
        'latLngPoints': latLngPoints,
      };

  factory ActivityRecord.fromJson(Map<String, dynamic> json) {
    final rawPts = (json['latLngPoints'] as List?) ?? [];
    final pts = rawPts
        .whereType<List>()
        .where((e) => e.length >= 2)
        .map((e) => [(e[0] as num).toDouble(), (e[1] as num).toDouble()])
        .toList();
    return ActivityRecord(
      id: (json['id'] as num?)?.toInt() ?? 0,
      date: (json['date'] ?? '').toString(),
      type: (json['type'] ?? 'Run').toString(),
      name: (json['name'] ?? '未命名運動').toString(),
      distKm: (json['distKm'] as num?)?.toDouble() ?? 0.0,
      timeMin: (json['timeMin'] as num?)?.toDouble() ?? 0.0,
      paceOrSpeed: (json['paceOrSpeed'] ?? '--').toString(),
      elevGain: (json['elevGain'] ?? '').toString(),
      avgHr: (json['avgHr'] ?? '').toString(),
      maxHr: (json['maxHr'] ?? '').toString(),
      cadence: (json['cadence'] ?? '').toString(),
      gearName: (json['gearName'] ?? '').toString(),
      deviceName: (json['deviceName'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      latLngPoints: pts,
    );
  }
}
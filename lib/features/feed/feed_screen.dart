import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/activity_record.dart';
import '../../services/gemini_service.dart';
import '../../services/live_track_service.dart';
import '../../services/strava_service.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  List<ActivityRecord> _activities = [];
  bool _loading = false;
  bool _liveActive = LiveTrackService.instance.isTracking;

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    final list = await StravaService.loadCachedActivities();
    if (mounted) setState(() => _activities = list);
  }

  Future<void> _syncNow() async {
    setState(() => _loading = true);
    try {
      final msg = await StravaService.syncActivities(pages: 2);
      await _loadLocal();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleLiveTrack() async {
    if (_liveActive) {
      await LiveTrackService.instance.stopTracking();
      setState(() => _liveActive = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已結束運動並停止即時位置分享')));
      }
      return;
    }

    final url = await LiveTrackService.instance.startAndNotifyFriends();
    if (url == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('⚠️ 請先開啟手機 GPS 並允許定位權限')));
      }
      return;
    }

    setState(() => _liveActive = true);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('已啟動背景定位並發送親友通知！'),
          action: SnackBarAction(
            label: '分享連結',
            onPressed: () => Share.share('我開始運動了，點開地圖查看我的即時位置：$url'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // 頂部一鍵 LiveTrack 通知列 + 同步按鈕
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _liveActive ? const Color(0xFFDC2626) : const Color(0xFFFC5200),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  onPressed: _toggleLiveTrack,
                  icon: Icon(_liveActive ? Icons.stop_circle : Icons.share_location, size: 20),
                  label: Text(
                    _liveActive ? '結束運動並停止通知' : '開始運動並發信通知親友',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                onPressed: _loading ? null : _syncNow,
                icon: _loading
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.sync, color: Color(0xFFFC5200)),
                tooltip: '同步 Strava 紀錄',
              ),
            ],
          ),
        ),
        Expanded(
          child: _activities.isEmpty
              ? const Center(child: Text('尚無紀錄，請先至「我」登入 Strava 後點擊右上角同步'))
              : ListView.builder(
                  padding: const EdgeInsets.all(10),
                  itemCount: _activities.length,
                  itemBuilder: (context, index) {
                    final item = _activities[index];
                    return _ActivityCard(
                      record: item,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => ActivityDetailPage(record: item)),
                        );
                        _loadLocal();
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _ActivityCard extends StatelessWidget {
  final ActivityRecord record;
  final VoidCallback onTap;
  const _ActivityCard({required this.record, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final pts = record.latLngPoints.map((e) => LatLng(e[0], e[1])).toList();

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    record.isRide ? Icons.directions_bike : Icons.directions_run,
                    color: const Color(0xFFFC5200),
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(record.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ),
                  Text(record.date, style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _statCol('距離', '${record.distKm.toStringAsFixed(2)} km'),
                  _statCol(record.isRide ? '均速' : '配速', record.paceOrSpeed),
                  _statCol('時間', '${record.timeMin.round()} 分'),
                  if (record.avgHr.isNotEmpty) _statCol('平均心率', record.avgHr),
                ],
              ),
              if (pts.length >= 2) ...[
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    height: 165,
                    child: IgnorePointer(
                      child: FlutterMap(
                        options: MapOptions(
                          initialCenter: pts[pts.length ~/ 2],
                          initialZoom: 13.0,
                        ),
                        children: [
                          TileLayer(
                            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.endurance.ai',
                          ),
                          PolylineLayer(
                            polylines: [
                              Polyline(points: pts, color: const Color(0xFFFC5200), strokeWidth: 4.0),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCol(String label, String val) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        const SizedBox(height: 2),
        Text(val, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      ],
    );
  }
}

class ActivityDetailPage extends StatefulWidget {
  final ActivityRecord record;
  const ActivityDetailPage({super.key, required this.record});

  @override
  State<ActivityDetailPage> createState() => _ActivityDetailPageState();
}

class _ActivityDetailPageState extends State<ActivityDetailPage> {
  late ActivityRecord _rec;
  bool _fetching = false;
  String? _aiComment;
  bool _aiLoading = false;

  @override
  void initState() {
    super.initState();
    _rec = widget.record;
    _fetchDetails();
  }

  Future<void> _fetchDetails() async {
    setState(() => _fetching = true);
    final enriched = await StravaService.enrichActivityDetail(_rec);
    if (mounted) {
      setState(() {
        _rec = enriched;
        _fetching = false;
      });
    }
  }

  Future<void> _runAiComment() async {
    setState(() => _aiLoading = true);
    final res = await GeminiService.analyzeSingleActivity(_rec);
    if (mounted) {
      setState(() {
        _aiComment = res;
        _aiLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pts = _rec.latLngPoints.map((e) => LatLng(e[0], e[1])).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(_rec.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        actions: [
          if (_fetching)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (pts.length >= 2)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 240,
                child: FlutterMap(
                  options: MapOptions(initialCenter: pts[pts.length ~/ 2], initialZoom: 13.5),
                  children: [
                    TileLayer(
                      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.endurance.ai',
                    ),
                    PolylineLayer(
                      polylines: [Polyline(points: pts, color: const Color(0xFFFC5200), strokeWidth: 4.5)],
                    ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: pts.first,
                          width: 18,
                          height: 18,
                          child: const Icon(Icons.play_circle_fill, color: Colors.green, size: 18),
                        ),
                        Marker(
                          point: pts.last,
                          width: 18,
                          height: 18,
                          child: const Icon(Icons.flag_circle, color: Colors.red, size: 18),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
          Card(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 24,
                runSpacing: 14,
                children: [
                  _metric('日期', _rec.date),
                  _metric('距離', '${_rec.distKm.toStringAsFixed(2)} km'),
                  _metric('時間', '${_rec.timeMin.round()} 分鐘'),
                  _metric(_rec.isRide ? '均速' : '配速', _rec.paceOrSpeed),
                  if (_rec.avgHr.isNotEmpty) _metric('平均心率', _rec.avgHr),
                  if (_rec.maxHr.isNotEmpty) _metric('最大心率', _rec.maxHr),
                  if (_rec.elevGain.isNotEmpty) _metric('總爬升', _rec.elevGain),
                  if (_rec.cadence.isNotEmpty) _metric('步頻/踏頻', _rec.cadence),
                  if (_rec.gearName.isNotEmpty) _metric('使用裝備', _rec.gearName),
                  if (_rec.deviceName.isNotEmpty) _metric('記錄裝置', _rec.deviceName),
                ],
              ),
            ),
          ),
          if (_rec.description.isNotEmpty) ...[
            const SizedBox(height: 10),
            Card(
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(_rec.description, style: const TextStyle(fontSize: 14)),
              ),
            ),
          ],
          const SizedBox(height: 12),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFC5200),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: _aiLoading ? null : _runAiComment,
            icon: const Icon(Icons.timer),
            label: Text(_aiLoading ? 'AI 教練分析中...' : '生成 AI 單趟訓練講評'),
          ),
          if (_aiComment != null) ...[
            const SizedBox(height: 12),
            Card(
              color: const Color(0xFFFFF7ED),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(_aiComment!, style: const TextStyle(fontSize: 14, height: 1.5)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metric(String title, String val) {
    return SizedBox(
      width: 130,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const SizedBox(height: 3),
          Text(val, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        ],
      ),
    );
  }
}
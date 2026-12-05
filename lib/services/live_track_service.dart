import 'dart:async';
import 'dart:convert';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class LiveTrackService {
  static final LiveTrackService instance = LiveTrackService._();
  LiveTrackService._();

  StreamSubscription<Position>? _sub;
  bool isTracking = false;
  String? currentSessionId;
  String? lastShareUrl;

  Future<String?> startAndNotifyFriends() async {
    bool enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) return null;

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied) return null;
    }
    if (perm == LocationPermission.deniedForever) return null;

    final prefs = await SharedPreferences.getInstance();
    final apiEndpoint = (prefs.getString('livetrack_api_url') ?? '').trim();
    final viewerBaseUrl = (prefs.getString('livetrack_view_url') ?? '').trim();
    final notifyEmails = (prefs.getString('livetrack_notify_emails') ?? '').trim();

    final sessionId = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
    currentSessionId = sessionId;
    isTracking = true;

    final firstPos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
    final googleMapLink = 'https://www.google.com/maps?q=${firstPos.latitude},${firstPos.longitude}';
    final shareUrl = viewerBaseUrl.isNotEmpty ? '$viewerBaseUrl?id=$sessionId' : googleMapLink;
    lastShareUrl = shareUrl;

    if (apiEndpoint.isNotEmpty) {
      await _postPayload(apiEndpoint, {
        'action': 'start',
        'sessionId': sessionId,
        'lat': firstPos.latitude,
        'lng': firstPos.longitude,
        'notifyEmails': notifyEmails,
        'shareUrl': shareUrl,
        'googleMapUrl': googleMapLink,
        'status': 'active',
      });
    }

    _sub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 15),
    ).listen((pos) async {
      if (apiEndpoint.isNotEmpty) {
        await _postPayload(apiEndpoint, {
          'action': 'update',
          'sessionId': sessionId,
          'lat': pos.latitude,
          'lng': pos.longitude,
          'speed': pos.speed,
          'status': 'active',
        });
      }
    });

    return shareUrl;
  }

  Future<void> stopTracking() async {
    await _sub?.cancel();
    _sub = null;
    final prefs = await SharedPreferences.getInstance();
    final apiEndpoint = (prefs.getString('livetrack_api_url') ?? '').trim();
    final notifyEmails = (prefs.getString('livetrack_notify_emails') ?? '').trim();

    if (apiEndpoint.isNotEmpty && currentSessionId != null) {
      await _postPayload(apiEndpoint, {
        'action': 'stop',
        'sessionId': currentSessionId,
        'notifyEmails': notifyEmails,
        'status': 'finished',
      });
    }
    isTracking = false;
    currentSessionId = null;
  }

  Future<void> _postPayload(String url, Map<String, dynamic> body) async {
    try {
      await http.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );
    } catch (_) {}
  }
}
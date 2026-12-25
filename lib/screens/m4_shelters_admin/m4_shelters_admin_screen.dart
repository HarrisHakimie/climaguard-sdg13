import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'm4_map_embed_stub.dart'
    if (dart.library.js_interop) 'm4_map_embed_web.dart';

import '../../models/shelter_model.dart' show Shelter;
import '../../services/data_signal.dart';
import '../../services/database_helper.dart';
import '../../theme/app_theme.dart';

enum ShelterStatus { open, limited, full }

enum FrontlinerAgency {
  all,
  pdrm,
  bomba,
  apm,
  jkm,
  kkm,
}

class FrontlinerUnit {
  final String name;
  final FrontlinerAgency agency;
  final String role;
  final String hotline;
  final double? latitude;
  final double? longitude;
  final String mapsQuery;

  const FrontlinerUnit({
    required this.name,
    required this.agency,
    required this.role,
    required this.hotline,
    this.latitude,
    this.longitude,
    required this.mapsQuery,
  });
}

class ReliefShelter {
  final String id;
  final String name;
  final String district;
  final double latitude;
  final double longitude;
  final int capacity;
  int occupied;
  final String contactPhone;
  final List<FrontlinerAgency> agencies;
  final ShelterStatus status;
  final bool isDemo;
  DateTime lastSynced;

  // True for a centre that comes from the ClimaGuard database (the same
  // centres the Readiness tab registers people into). Its occupied number,
  // status and agencies are read from the database, never simulated.
  final bool isRegistered;
  // People registered through the Readiness tab at this centre.
  final int registeredPeople;

  ReliefShelter({
    required this.id,
    required this.name,
    required this.district,
    required this.latitude,
    required this.longitude,
    required this.capacity,
    required this.occupied,
    required this.contactPhone,
    required this.agencies,
    required this.status,
    this.isDemo = false,
    this.isRegistered = false,
    this.registeredPeople = 0,
    required this.lastSynced,
  });

  /// Builds the Shelters-tab view of one database shelter.
  factory ReliefShelter.fromDatabase(Shelter s, {required DateTime syncedAt}) {
    final agencies = s.agencies
        .map(_agencyFromKey)
        .whereType<FrontlinerAgency>()
        .toList();
    return ReliefShelter(
      id: 'DB-${s.shelterId}',
      name: s.name,
      district: s.district,
      // A shelter without coordinates keeps 0,0 (see hasCoordinates).
      latitude: s.latitude ?? 0,
      longitude: s.longitude ?? 0,
      capacity: s.capacity,
      occupied: s.occupied,
      contactPhone: s.contactPhone,
      agencies: agencies,
      status: _statusFromText(s.status),
      isRegistered: true,
      registeredPeople: s.registeredPeople,
      lastSynced: syncedAt,
    );
  }

  // Agency keys in the database: pdrm, bomba, apm, jkm, kkm.
  static FrontlinerAgency? _agencyFromKey(String key) {
    for (final agency in FrontlinerAgency.values) {
      if (agency != FrontlinerAgency.all && agency.name == key) return agency;
    }
    return null;
  }

  // Status text in the database: Open, Limited, Full.
  static ShelterStatus _statusFromText(String text) {
    switch (text.toLowerCase()) {
      case 'full':
        return ShelterStatus.full;
      case 'limited':
        return ShelterStatus.limited;
      default:
        return ShelterStatus.open;
    }
  }

  bool get hasCoordinates => !(latitude == 0 && longitude == 0);

  int get availableSlots => (capacity - occupied).clamp(0, capacity);

  double get occupancyRatio =>
      capacity <= 0 ? 0 : (occupied / capacity).clamp(0.0, 1.0);
}

class M4SheltersAdminScreen extends StatefulWidget {
  const M4SheltersAdminScreen({super.key});

  @override
  State<M4SheltersAdminScreen> createState() => _M4SheltersAdminScreenState();
}

class _M4SheltersAdminScreenState extends State<M4SheltersAdminScreen> {
  static const double _uniklLat = 3.15933;
  static const double _uniklLng = 101.70137;

  static const List<String> _overpassEndpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
  ];

  Position? _currentPosition;
  StreamSubscription<Position>? _positionSub;
  DateTime? _lastOverpassFetch;
  double? _lastFetchedLat;
  double? _lastFetchedLng;
  double? _lastFetchedRadiusKm;

  int _fetchGeneration = 0;
  Timer? _radiusDebounce;

  String _areaName = 'Detecting place...';
  String _locationLabel = 'Starting real-time GPS...';
  bool _isLocating = false;
  bool _isLoadingNearby = false;
  bool _demoUniklEnabled = false;
  String? _feedNotice;

  double _radiusKm = 5.0;

  // Standby default: 0 sheltered unless user enables drill simulation.
  bool _liveFeedEnabled = false;
  Timer? _feedTimer;
  final Random _rng = Random();

  String _searchQuery = '';
  ShelterStatus? _statusFilter;
  FrontlinerAgency _agencyFilter = FrontlinerAgency.all;
  String? _expandedMapId;

  List<FrontlinerUnit> _liveFrontliners = [];
  List<ReliefShelter> _liveShelters = [];

  // Evacuation centres from the ClimaGuard database. These are the same
  // centres the Readiness tab registers people into, so the numbers tally.
  List<ReliefShelter> _registeredShelters = [];
  bool _registeredLoaded = false;
  String? _registeredError;

  static List<FrontlinerUnit> _defaultNationalHotlines() => const [
        FrontlinerUnit(
          name: 'MERS 999 Emergency Dispatch',
          agency: FrontlinerAgency.pdrm,
          role: 'Unified emergency routing (PDRM / Bomba / APM / KKM)',
          hotline: '999',
          mapsQuery: 'Police station near me',
        ),
        FrontlinerUnit(
          name: 'Bomba Rescue Line',
          agency: FrontlinerAgency.bomba,
          role: 'Water rescue, flood extraction & hazard assessment',
          hotline: '994',
          mapsQuery: 'Fire station near me',
        ),
        FrontlinerUnit(
          name: 'APM Disaster Operations',
          agency: FrontlinerAgency.apm,
          role: 'Shelter setup, logistics & rapid response',
          hotline: '03-2203 2100',
          mapsQuery: 'Civil defence Malaysia',
        ),
        FrontlinerUnit(
          name: 'JKM Welfare & Relief Info',
          agency: FrontlinerAgency.jkm,
          role: 'Evacuee registration, welfare kits & relief aid',
          hotline: '03-8323 1656',
          mapsQuery: 'Jabatan Kebajikan Masyarakat',
        ),
        FrontlinerUnit(
          name: 'KKM Health & Triage',
          agency: FrontlinerAgency.kkm,
          role: 'First aid, triage & sanitation monitoring',
          hotline: '03-8881 0200',
          mapsQuery: 'Hospital or clinic near me',
        ),
      ];

  List<FrontlinerUnit> get _demoUniklFrontliners => const [
        FrontlinerUnit(
          name: 'UniKL MIIT Campus Security & PBSM (Demo)',
          agency: FrontlinerAgency.apm,
          role: 'Campus assembly coordination, first aid & headcount',
          hotline: '03-2175 4000',
          latitude: _uniklLat,
          longitude: _uniklLng,
          mapsQuery:
              'Universiti Kuala Lumpur MIIT, 1016 Jalan Sultan Ismail, Kuala Lumpur',
        ),
        FrontlinerUnit(
          name: 'IPD Dang Wangi (PDRM Demo)',
          agency: FrontlinerAgency.pdrm,
          role: 'Perimeter control & evacuation escort near UniKL MIIT',
          hotline: '03-2600 2222',
          latitude: 3.15660,
          longitude: 101.69890,
          mapsQuery: 'Ibu Pejabat Polis Daerah Dang Wangi, Kuala Lumpur',
        ),
        FrontlinerUnit(
          name: 'BBP Hang Tuah (Bomba Demo)',
          agency: FrontlinerAgency.bomba,
          role: 'Flash flood rescue & utility shutoff support',
          hotline: '03-2274 4444',
          latitude: 3.14490,
          longitude: 101.69870,
          mapsQuery: 'Balai Bomba dan Penyelamat Hang Tuah, Kuala Lumpur',
        ),
        FrontlinerUnit(
          name: 'Klinik Kesihatan Tanglin (KKM Demo)',
          agency: FrontlinerAgency.kkm,
          role: 'Triage, heat/flood health check & relief meds',
          hotline: '03-2615 5555',
          latitude: 3.15280,
          longitude: 101.68840,
          mapsQuery: 'Klinik Kesihatan Tanglin, Kuala Lumpur',
        ),
      ];

  /// Active origin used for BOTH distance calculations AND Google Maps directions.
  /// In Demo mode, this locks to Menara UniKL MIIT instead of live house GPS.
  (double, double)? get _activeOrigin {
    if (_demoUniklEnabled) return (_uniklLat, _uniklLng);
    final pos = _currentPosition;
    if (pos == null) return null;
    return (pos.latitude, pos.longitude);
  }

  List<FrontlinerUnit> get _activeFrontliners {
    if (_demoUniklEnabled) {
      final list = List<FrontlinerUnit>.from(_demoUniklFrontliners);
      list.sort((a, b) {
        final da = _distanceKm(a.latitude, a.longitude) ?? double.infinity;
        final db = _distanceKm(b.latitude, b.longitude) ?? double.infinity;
        return da.compareTo(db);
      });
      return list;
    }

    final pos = _currentPosition;
    if (pos == null) return [];

    final inRadius = _liveFrontliners.where((u) {
      if (u.latitude == null || u.longitude == null) return false;
      final distKm = Geolocator.distanceBetween(
            pos.latitude,
            pos.longitude,
            u.latitude!,
            u.longitude!,
          ) /
          1000.0;
      return distKm <= _radiusKm;
    }).toList();

    inRadius.sort((a, b) {
      final da = _distanceKm(a.latitude, a.longitude) ?? double.infinity;
      final db = _distanceKm(b.latitude, b.longitude) ?? double.infinity;
      return da.compareTo(db);
    });

    return inRadius;
  }

  // Registered centres (database) are always listed, in live GPS mode and in
  // the UniKL demo mode. The unverified OpenStreetMap places are added next to
  // them in live mode only.
  List<ReliefShelter> get _activeShelters => [
        ..._registeredShelters,
        if (!_demoUniklEnabled) ..._liveShelters,
      ];

  @override
  void initState() {
    super.initState();
    // Reload when the Readiness tab or the admin panel changes any record,
    // so both tabs show the same numbers without restarting the app.
    appDataChanged.addListener(_loadRegisteredShelters);
    _loadRegisteredShelters();
    _startRealtimeLocationTracking();
  }

  Future<void> _loadRegisteredShelters() async {
    try {
      final rows = await DatabaseHelper.instance.getAllShelters();
      if (!mounted) return;
      final now = DateTime.now();
      setState(() {
        _registeredShelters = rows
            .map((s) => ReliefShelter.fromDatabase(s, syncedAt: now))
            .toList();
        _registeredLoaded = true;
        _registeredError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _registeredLoaded = true;
        _registeredError = 'Could not load registered centres: $e';
      });
    }
  }

  @override
  void dispose() {
    appDataChanged.removeListener(_loadRegisteredShelters);
    _positionSub?.cancel();
    _feedTimer?.cancel();
    _radiusDebounce?.cancel();
    super.dispose();
  }

  void _onRadiusChanged(double value) {
    setState(() => _radiusKm = value);
    if (_demoUniklEnabled) return;

    _radiusDebounce?.cancel();
    _radiusDebounce = Timer(const Duration(milliseconds: 350), () {
      final pos = _currentPosition;
      if (pos != null && mounted && !_demoUniklEnabled) {
        _triggerLiveFetch(pos.latitude, pos.longitude, _radiusKm);
      }
    });
  }

  Future<void> _startRealtimeLocationTracking() async {
    setState(() {
      _isLocating = true;
      _locationLabel = 'Checking GPS permission...';
    });

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        setState(() {
          _isLocating = false;
          _locationLabel = 'GPS off • Enable location or use Demo: UniKL MIIT';
        });
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        setState(() {
          _isLocating = false;
          _locationLabel =
              'GPS denied • Enable permission or use Demo: UniKL MIIT';
        });
        return;
      }

      final initial = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          timeLimit: Duration(seconds: 12),
        ),
      );
      _onPositionUpdate(initial, forceFetch: true);

      await _positionSub?.cancel();
      const settings = LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 10,
      );
      _positionSub = Geolocator.getPositionStream(locationSettings: settings)
          .listen(
        (pos) => _onPositionUpdate(pos),
        onError: (_) {
          if (mounted) {
            setState(() => _isLocating = false);
          }
        },
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLocating = false;
        _locationLabel = 'GPS fix delayed • Tap Refresh GPS or Demo: UniKL MIIT';
      });
    }
  }

  void _onPositionUpdate(Position pos, {bool forceFetch = false}) {
    if (!mounted) return;

    final prev = _currentPosition;
    if (!forceFetch &&
        prev != null &&
        pos.accuracy > 150 &&
        prev.accuracy < pos.accuracy * 0.5) {
      return;
    }

    setState(() {
      _currentPosition = pos;
      _isLocating = false;
      _locationLabel =
          'Live GPS: ${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)} (±${pos.accuracy.round()}m)';
    });

    if (_demoUniklEnabled) return;

    final now = DateTime.now();
    final movedMeters = (_lastFetchedLat != null && _lastFetchedLng != null)
        ? Geolocator.distanceBetween(
            _lastFetchedLat!,
            _lastFetchedLng!,
            pos.latitude,
            pos.longitude,
          )
        : double.infinity;
    final radiusChanged = _lastFetchedRadiusKm != _radiusKm;
    final cooldownElapsed = _lastOverpassFetch == null ||
        now.difference(_lastOverpassFetch!) > const Duration(seconds: 15);

    if (forceFetch || radiusChanged || (movedMeters >= 150 && cooldownElapsed)) {
      _triggerLiveFetch(pos.latitude, pos.longitude, _radiusKm);
    }
  }

  Future<void> _triggerLiveFetch(double lat, double lng, double radiusKm) async {
    final gen = ++_fetchGeneration;
    _lastOverpassFetch = DateTime.now();
    _lastFetchedLat = lat;
    _lastFetchedLng = lng;
    _lastFetchedRadiusKm = radiusKm;
    await Future.wait([
      _reverseGeocodeArea(lat, lng),
      _fetchNearbyFromOverpass(lat, lng, radiusKm, gen),
    ]);
  }

  Future<void> _reverseGeocodeArea(double lat, double lng) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'lat': lat.toStringAsFixed(6),
        'lon': lng.toStringAsFixed(6),
        'format': 'jsonv2',
      });
      final res = await http.get(
        uri,
        headers: {'User-Agent': 'ClimaGuard-SDG13/1.0'},
      ).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final addr = (data['address'] as Map<String, dynamic>?) ?? {};
        final local = addr['suburb'] ??
            addr['neighbourhood'] ??
            addr['village'] ??
            addr['town'];
        final district = addr['city_district'] ??
            addr['city'] ??
            addr['county'] ??
            addr['state'];
        final parts = <String>[
          if (local != null && local.toString().trim().isNotEmpty)
            local.toString().trim(),
          if (district != null &&
              district.toString().trim().isNotEmpty &&
              district.toString().trim() != local?.toString().trim())
            district.toString().trim(),
        ];
        setState(() {
          _areaName = parts.isNotEmpty ? parts.join(', ') : 'Current GPS Area';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _areaName = 'Current GPS Area');
    }
  }

  Future<Map<String, dynamic>?> _queryOverpass(
    String ql,
    int generation,
  ) async {
    for (final endpoint in _overpassEndpoints) {
      if (!mounted || generation != _fetchGeneration) return null;
      try {
        final res = await http
            .post(
              Uri.parse(endpoint),
              headers: {'Content-Type': 'application/x-www-form-urlencoded'},
              body: {'data': ql},
            )
            .timeout(const Duration(seconds: 16));

        if (res.statusCode == 200) {
          return jsonDecode(res.body) as Map<String, dynamic>;
        }
      } catch (_) {
        // Try next mirror
      }
    }
    return null;
  }

  Future<void> _fetchNearbyFromOverpass(
    double lat,
    double lng,
    double radiusKm,
    int generation,
  ) async {
    if (!mounted) return;
    setState(() {
      _isLoadingNearby = true;
      _feedNotice = null;
    });

    final radiusMeters = (radiusKm * 1000).round();

    final frontlinerQuery = '''
[out:json][timeout:20];
(
  nwr["amenity"="police"](around:$radiusMeters,$lat,$lng);
  nwr["amenity"="fire_station"](around:$radiusMeters,$lat,$lng);
  nwr["amenity"="hospital"](around:$radiusMeters,$lat,$lng);
  nwr["amenity"="clinic"](around:$radiusMeters,$lat,$lng);
);
out center 150;
''';

    final shelterQuery = '''
[out:json][timeout:20];
(
  nwr["amenity"="community_centre"](around:$radiusMeters,$lat,$lng);
  nwr["amenity"="townhall"](around:$radiusMeters,$lat,$lng);
  nwr["leisure"="sports_centre"](around:$radiusMeters,$lat,$lng);
  nwr["amenity"="school"](around:$radiusMeters,$lat,$lng);
);
out center 150;
''';

    final results = await Future.wait([
      _queryOverpass(frontlinerQuery, generation),
      _queryOverpass(shelterQuery, generation),
    ]);

    if (!mounted || generation != _fetchGeneration) return;

    final frontlinerData = results[0];
    final shelterData = results[1];

    if (frontlinerData == null && shelterData == null) {
      setState(() {
        _isLoadingNearby = false;
        _feedNotice =
            'Overpass mirrors busy/timed out — keeping last verified results or tap Refresh GPS.';
      });
      return;
    }

    final liveFrontliners = <FrontlinerUnit>[];
    final seenFrontlinerNames = <String>{};

    for (final raw in (frontlinerData?['elements'] as List<dynamic>? ?? [])) {
      final item = raw as Map<String, dynamic>;
      final tags = (item['tags'] as Map<String, dynamic>?) ?? {};
      final name = (tags['name'] ?? tags['name:en'] ?? '').toString().trim();
      if (name.isEmpty) continue;

      final center = item['center'] as Map<String, dynamic>?;
      final itemLat = (item['lat'] as num?)?.toDouble() ??
          (center?['lat'] as num?)?.toDouble();
      final itemLng = (item['lon'] as num?)?.toDouble() ??
          (center?['lon'] as num?)?.toDouble();
      if (itemLat == null || itemLng == null) continue;

      final distMeters = Geolocator.distanceBetween(lat, lng, itemLat, itemLng);
      if (distMeters > radiusMeters) continue;

      final amenity = (tags['amenity'] ?? '').toString();
      final phone = (tags['phone'] ?? tags['contact:phone'] ?? '').toString();
      final key = '$amenity:${name.toLowerCase()}';
      if (!seenFrontlinerNames.add(key)) continue;

      final distLabel = _formatDistanceMeters(distMeters);
      if (amenity == 'police') {
        liveFrontliners.add(
          FrontlinerUnit(
            name: name,
            agency: FrontlinerAgency.pdrm,
            role: 'Police station ($distLabel) • perimeter & escort',
            hotline: phone.isNotEmpty ? phone : '999',
            latitude: itemLat,
            longitude: itemLng,
            mapsQuery: '$itemLat,$itemLng',
          ),
        );
      } else if (amenity == 'fire_station') {
        liveFrontliners.add(
          FrontlinerUnit(
            name: name,
            agency: FrontlinerAgency.bomba,
            role: 'Fire & rescue ($distLabel) • flood response',
            hotline: phone.isNotEmpty ? phone : '994',
            latitude: itemLat,
            longitude: itemLng,
            mapsQuery: '$itemLat,$itemLng',
          ),
        );
      } else {
        liveFrontliners.add(
          FrontlinerUnit(
            name: name,
            agency: FrontlinerAgency.kkm,
            role: 'Medical/clinic ($distLabel) • triage & first aid',
            hotline: phone.isNotEmpty ? phone : '999',
            latitude: itemLat,
            longitude: itemLng,
            mapsQuery: '$itemLat,$itemLng',
          ),
        );
      }
    }

    final liveShelters = <ReliefShelter>[];
    final seenShelterNames = <String>{};
    final now = DateTime.now();

    for (final raw in (shelterData?['elements'] as List<dynamic>? ?? [])) {
      final item = raw as Map<String, dynamic>;
      final tags = (item['tags'] as Map<String, dynamic>?) ?? {};
      final name = (tags['name'] ?? tags['name:en'] ?? '').toString().trim();
      if (name.isEmpty) continue;

      final center = item['center'] as Map<String, dynamic>?;
      final itemLat = (item['lat'] as num?)?.toDouble() ??
          (center?['lat'] as num?)?.toDouble();
      final itemLng = (item['lon'] as num?)?.toDouble() ??
          (center?['lon'] as num?)?.toDouble();
      if (itemLat == null || itemLng == null) continue;

      final distMeters = Geolocator.distanceBetween(lat, lng, itemLat, itemLng);
      if (distMeters > radiusMeters) continue;

      final amenity = (tags['amenity'] ?? '').toString();
      final leisure = (tags['leisure'] ?? '').toString();
      final phone = (tags['phone'] ?? tags['contact:phone'] ?? '').toString();
      final key = name.toLowerCase();
      if (!seenShelterNames.add(key)) continue;

      final cap = amenity == 'school'
          ? 300
          : leisure == 'sports_centre'
              ? 400
              : 220;
      liveShelters.add(
        ReliefShelter(
          id: 'OSM-${item['id']}',
          name: name,
          district: '$_areaName (${_formatDistanceMeters(distMeters)})',
          latitude: itemLat,
          longitude: itemLng,
          capacity: cap,
          occupied: 0,
          contactPhone: phone.isNotEmpty ? phone : '03-8323 1656',
          agencies: const [
            FrontlinerAgency.pdrm,
            FrontlinerAgency.apm,
            FrontlinerAgency.jkm,
          ],
          status: ShelterStatus.open,
          lastSynced: now,
        ),
      );
    }

    liveFrontliners.sort((a, b) => Geolocator
        .distanceBetween(lat, lng, a.latitude!, a.longitude!)
        .compareTo(
            Geolocator.distanceBetween(lat, lng, b.latitude!, b.longitude!)));

    liveShelters.sort((a, b) => Geolocator
        .distanceBetween(lat, lng, a.latitude, a.longitude)
        .compareTo(
            Geolocator.distanceBetween(lat, lng, b.latitude, b.longitude)));

    if (!mounted || generation != _fetchGeneration) return;
    setState(() {
      _liveFrontliners = liveFrontliners;
      _liveShelters = liveShelters;
      _isLoadingNearby = false;
      _feedNotice =
          'Strict ${radiusKm.toStringAsFixed(0)} km live match around $_areaName: '
          '${liveFrontliners.length} frontliners, ${liveShelters.length} shelters.';
    });
  }

  String _formatDistanceMeters(double meters) {
    if (meters < 1000) return '${meters.round()} m';
    return '${(meters / 1000).toStringAsFixed(1)} km';
  }

  void _toggleDemoUnikl() {
    _radiusDebounce?.cancel();
    setState(() {
      _demoUniklEnabled = !_demoUniklEnabled;
      _agencyFilter = FrontlinerAgency.all;
      _expandedMapId = null;
    });

    if (!_demoUniklEnabled && _currentPosition != null) {
      _triggerLiveFetch(
        _currentPosition!.latitude,
        _currentPosition!.longitude,
        _radiusKm,
      );
    }
  }

  void _startFeedTimer() {
    _feedTimer?.cancel();
    if (!_liveFeedEnabled) return;
    _feedTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (!mounted) return;
      setState(() {
        // Only the unverified OpenStreetMap places drift. Registered centres
        // always show the real numbers from the database.
        for (final s in _liveShelters) {
          s.occupied = (s.occupied + _rng.nextInt(5)).clamp(0, s.capacity);
          s.lastSynced = DateTime.now();
        }
      });
    });
  }

  void _resetStandbyZero() {
    _feedTimer?.cancel();
    setState(() {
      _liveFeedEnabled = false;
      for (final s in _liveShelters) {
        s.occupied = 0;
        s.lastSynced = DateTime.now();
      }
    });
  }

  Future<void> _openCurrentLocationInMaps() async {
    final origin = _activeOrigin;
    if (origin == null) return;
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '${origin.$1},${origin.$2}',
    });
    await _launchUri(uri, 'Could not open current location in Google Maps');
  }

  Future<void> _openDirections({
    required double destLat,
    required double destLng,
    String? fallbackQuery,
    required String label,
  }) async {
    final origin = _activeOrigin;

    final params = <String, String>{
      'api': '1',
      'destination': (destLat != 0 || destLng != 0)
          ? '$destLat,$destLng'
          : (fallbackQuery ?? ''),
      'travelmode': 'driving',
    };
    if (origin != null) {
      params['origin'] = '${origin.$1},${origin.$2}';
    }

    final uri = Uri.https('www.google.com', '/maps/dir/', params);
    await _launchUri(uri, 'Could not open directions for $label');
  }

  Future<void> _launchUri(Uri uri, String errorMessage) async {
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMessage)),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMessage)),
        );
      }
    }
  }

  double? _distanceKm(double? lat, double? lng) {
    final origin = _activeOrigin;
    if (origin == null || lat == null || lng == null) return null;
    return Geolocator.distanceBetween(origin.$1, origin.$2, lat, lng) / 1000.0;
  }

  /// Distance of a shelter from the active origin, or null when either side
  /// has no position yet.
  double? _shelterDistanceKm(ReliefShelter s) =>
      s.hasCoordinates ? _distanceKm(s.latitude, s.longitude) : null;

  ShelterStatus _effectiveStatus(ReliefShelter s) {
    // Registered centres use the status stored by the database, so this tab
    // always agrees with the Readiness tab and the admin panel.
    if (s.isRegistered) return s.status;
    if (s.occupied >= s.capacity) return ShelterStatus.full;
    if (s.occupancyRatio >= 0.85) return ShelterStatus.limited;
    return ShelterStatus.open;
  }

  String _agencyLabel(FrontlinerAgency agency) {
    switch (agency) {
      case FrontlinerAgency.all:
        return 'All Units';
      case FrontlinerAgency.pdrm:
        return 'Polis (PDRM)';
      case FrontlinerAgency.bomba:
        return 'Bomba';
      case FrontlinerAgency.apm:
        return 'APM';
      case FrontlinerAgency.jkm:
        return 'JKM';
      case FrontlinerAgency.kkm:
        return 'KKM';
    }
  }

  List<ReliefShelter> get _visibleShelters {
    final query = _searchQuery.trim().toLowerCase();
    final radiusKm = _radiusKm;
    final items = _activeShelters.where((s) {
      // The radius slider only filters the unverified nearby places.
      // Registered centres are always listed, sorted by distance.
      if (!s.isRegistered && !_demoUniklEnabled && _currentPosition != null) {
        final d = Geolocator.distanceBetween(
              _currentPosition!.latitude,
              _currentPosition!.longitude,
              s.latitude,
              s.longitude,
            ) /
            1000.0;
        if (d > radiusKm) return false;
      }
      final matchesText = query.isEmpty ||
          s.name.toLowerCase().contains(query) ||
          s.district.toLowerCase().contains(query) ||
          s.agencies.any((a) => _agencyLabel(a).toLowerCase().contains(query));
      final status = _effectiveStatus(s);
      final matchesStatus = _statusFilter == null || status == _statusFilter;
      final matchesAgency = _agencyFilter == FrontlinerAgency.all ||
          s.agencies.contains(_agencyFilter);
      return matchesText && matchesStatus && matchesAgency;
    }).toList();

    items.sort((a, b) {
      final da = _shelterDistanceKm(a) ?? double.infinity;
      final db = _shelterDistanceKm(b) ?? double.infinity;
      return da.compareTo(db);
    });
    return items;
  }

  Color _statusColor(ShelterStatus status) {
    switch (status) {
      case ShelterStatus.open:
        return ClimaColors.safeGreen;
      case ShelterStatus.limited:
        return Colors.orange.shade700;
      case ShelterStatus.full:
        return ClimaColors.coralAlert;
    }
  }

  String _statusLabel(ShelterStatus status) {
    switch (status) {
      case ShelterStatus.open:
        return 'OPEN';
      case ShelterStatus.limited:
        return 'LIMITED';
      case ShelterStatus.full:
        return 'FULL';
    }
  }

  @override
  Widget build(BuildContext context) {
    final shelters = _visibleShelters;
    final frontliners = _activeFrontliners;
    // The summary counts the registered centres only, so its numbers are the
    // same as the Readiness tab. The unverified nearby places (estimated
    // capacity, no headcount) are not added to these totals.
    final baseShelters = _registeredShelters;
    final openCount =
        baseShelters.where((s) => _effectiveStatus(s) == ShelterStatus.open).length;
    final totalOccupied =
        baseShelters.fold<int>(0, (sum, s) => sum + s.occupied);
    final totalSlots =
        baseShelters.fold<int>(0, (sum, s) => sum + s.availableSlots);
    final totalRegistered =
        baseShelters.fold<int>(0, (sum, s) => sum + s.registeredPeople);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.my_location, color: ClimaColors.tealPrimary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _demoUniklEnabled
                                ? 'Demo Mode: Universiti Kuala Lumpur (MIIT)'
                                : _areaName,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            _demoUniklEnabled
                                ? 'Demo Origin: ${_uniklLat.toStringAsFixed(5)}, ${_uniklLng.toStringAsFixed(5)} (Menara UniKL MIIT)'
                                : _locationLabel,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: (_isLocating || _isLoadingNearby)
                          ? null
                          : () async {
                              if (_demoUniklEnabled) {
                                setState(() => _demoUniklEnabled = false);
                              }
                              await _startRealtimeLocationTracking();
                              final pos = _currentPosition;
                              if (pos != null) {
                                await _triggerLiveFetch(
                                  pos.latitude,
                                  pos.longitude,
                                  _radiusKm,
                                );
                              }
                            },
                      icon: (_isLocating || _isLoadingNearby)
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh, size: 18),
                      label: const Text('Refresh GPS'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      selected: _demoUniklEnabled,
                      avatar: const Icon(Icons.school, size: 16),
                      label: const Text('Demo: UniKL MIIT'),
                      onSelected: (_) => _toggleDemoUnikl(),
                    ),
                    OutlinedButton.icon(
                      onPressed:
                          _activeOrigin == null ? null : _openCurrentLocationInMaps,
                      icon: const Icon(Icons.directions, size: 16),
                      label: Text(
                        _demoUniklEnabled ? 'Demo Pin' : 'Get There (My Pin)',
                      ),
                    ),
                    if (_demoUniklEnabled)
                      const Chip(
                        label: Text('DEMO ORIGIN & DATA'),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                if (!_demoUniklEnabled) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Text('Strict radius: '),
                      Expanded(
                        child: Slider(
                          min: 1,
                          max: 20,
                          divisions: 19,
                          value: _radiusKm,
                          label: '${_radiusKm.round()} km',
                          onChanged: _onRadiusChanged,
                        ),
                      ),
                      Text('${_radiusKm.round()} km'),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'ClimaGuard registered centres: $totalRegistered people '
                  'registered via the Readiness tab (live from the database)',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _SummaryBox(
                        label: 'Status',
                        value: '$openCount / ${baseShelters.length} OPEN',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SummaryBox(
                        label: 'Sheltered Now',
                        value: '$totalOccupied',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SummaryBox(
                        label: 'Slots Ready',
                        value: '$totalSlots',
                      ),
                    ),
                  ],
                ),
                if (!_demoUniklEnabled && _feedNotice != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _feedNotice!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 8),
                // The drill only moves the unverified nearby places, which only
                // exist in live GPS mode. The registered centres never drift.
                if (!_demoUniklEnabled)
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 16,
                        color: _liveFeedEnabled
                            ? Colors.orange.shade700
                            : ClimaColors.safeGreen,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _liveFeedEnabled
                              ? 'Drill simulation ON (mock headcount for unverified places only)'
                              : 'Standby mode: unverified places show 0 sheltered',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      Switch(
                        value: _liveFeedEnabled,
                        onChanged: (v) {
                          setState(() => _liveFeedEnabled = v);
                          _startFeedTimer();
                        },
                      ),
                      IconButton(
                        tooltip: 'Reset unverified places to 0 (Standby)',
                        onPressed: _resetStandbyZero,
                        icon: const Icon(Icons.restart_alt, size: 20),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _demoUniklEnabled
              ? 'Demo Frontliners (from Menara UniKL MIIT)'
              : 'Nearby Frontliners within ${_radiusKm.round()} km ($_areaName)',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (!_demoUniklEnabled && _isLoadingNearby && frontliners.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          )
        else if (frontliners.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No OSM stations found within ${_radiusKm.round()} km. Emergency hotlines:',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _defaultNationalHotlines()
                        .map(
                          (h) => ActionChip(
                            label: Text('${h.name}: ${h.hotline}'),
                            onPressed: () => _openDirections(
                              destLat: 0,
                              destLng: 0,
                              fallbackQuery: h.mapsQuery,
                              label: h.name,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
          )
        else
          SizedBox(
            height: 128,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: frontliners.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final unit = frontliners[index];
                final selected = _agencyFilter == unit.agency;
                final dist = _distanceKm(unit.latitude, unit.longitude);
                final distText =
                    dist != null ? ' • ${dist.toStringAsFixed(1)} km' : '';
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() {
                    _agencyFilter =
                        selected ? FrontlinerAgency.all : unit.agency;
                  }),
                  child: Container(
                    width: 255,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: selected
                            ? ClimaColors.tealPrimary
                            : Theme.of(context).dividerColor,
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${unit.name}$distText',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: Text(
                            unit.role,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                unit.hotline,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                              ),
                              onPressed: () => _openDirections(
                                destLat: unit.latitude ?? 0,
                                destLng: unit.longitude ?? 0,
                                fallbackQuery: unit.mapsQuery,
                                label: unit.name,
                              ),
                              icon: const Icon(Icons.directions, size: 16),
                              label: const Text('Get There'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Search shelter, campus hall, or unit...',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => setState(() => _searchQuery = value),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _statusFilter == null,
                onSelected: (_) => setState(() => _statusFilter = null),
              ),
              const SizedBox(width: 8),
              ...ShelterStatus.values.map(
                (status) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_statusLabel(status)),
                    selected: _statusFilter == status,
                    onSelected: (_) => setState(() => _statusFilter = status),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Registered centres are shown straight away; the nearby search only
        // adds more places below them when it finishes.
        if (!_demoUniklEnabled && _isLoadingNearby)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: LinearProgressIndicator(),
          ),
        if (_registeredError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  _registeredError!,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          ),
        if (shelters.isEmpty && _registeredLoaded)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: Text(
                  'No shelters match the current search or filters.',
                ),
              ),
            ),
          )
        else
          ...shelters.map((shelter) {
            final distance = _shelterDistanceKm(shelter);
            final status = _effectiveStatus(shelter);
            final color = _statusColor(status);
            final showMap = _expandedMapId == shelter.id;
            final onDuty = shelter.agencies.map(_agencyLabel).join(', ');

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      onTap: () => setState(() {
                        _expandedMapId = showMap ? null : shelter.id;
                      }),
                      child: SizedBox(
                        height: showMap ? 190 : 92,
                        width: double.infinity,
                        child: showMap && kIsWeb
                            ? buildShelterMapEmbed(
                                viewType: 'osm-${shelter.id}',
                                lat: shelter.latitude,
                                lng: shelter.longitude,
                              )
                            : Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      ClimaColors.tealPrimary
                                          .withValues(alpha: 0.9),
                                      ClimaColors.tealDarkPrimary
                                          .withValues(alpha: 0.75),
                                    ],
                                  ),
                                ),
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.map_rounded,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            shelter.hasCoordinates
                                                ? '${shelter.latitude.toStringAsFixed(4)}, ${shelter.longitude.toStringAsFixed(4)}'
                                                : 'Location not set',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Text(
                                            kIsWeb
                                                ? 'Tap to open interactive map preview'
                                                : 'Map preview available on web build',
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.expand_more,
                                      color: Colors.white,
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      shelter.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontWeight: FontWeight.bold),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      distance != null
                                          ? '${shelter.district} • ${distance.toStringAsFixed(1)} km away'
                                          : '${shelter.district} • GPS pending',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Icon(
                                          shelter.isRegistered
                                              ? Icons.verified
                                              : Icons.help_outline,
                                          size: 14,
                                          color: shelter.isRegistered
                                              ? ClimaColors.tealPrimary
                                              : Colors.grey,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            shelter.isRegistered
                                                ? 'Registered centre (ClimaGuard database)'
                                                : 'Unverified place (OpenStreetMap) • estimated capacity',
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Chip(
                                label: Text(_statusLabel(status)),
                                backgroundColor: color.withValues(alpha: 0.14),
                                side: BorderSide(color: color),
                                labelStyle: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          LinearProgressIndicator(
                            value: shelter.occupancyRatio,
                            color: color,
                            minHeight: 7,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${shelter.occupied}/${shelter.capacity} occupied • ${shelter.availableSlots} slots ready • Hotline: ${shelter.contactPhone}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (shelter.isRegistered) ...[
                            const SizedBox(height: 4),
                            Text(
                              onDuty.isEmpty
                                  ? '${shelter.registeredPeople} registered via the Readiness tab'
                                  : '${shelter.registeredPeople} registered via the Readiness tab • On duty: $onDuty',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonalIcon(
                              onPressed: () => _openDirections(
                                destLat: shelter.latitude,
                                destLng: shelter.longitude,
                                fallbackQuery:
                                    '${shelter.name}, ${shelter.district}',
                                label: shelter.name,
                              ),
                              icon: const Icon(Icons.directions, size: 18),
                              label: Text(
                                distance != null
                                    ? 'Get There (${distance.toStringAsFixed(1)} km)'
                                    : 'Get There',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _SummaryBox extends StatelessWidget {
  final String label;
  final String value;

  const _SummaryBox({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          const SizedBox(height: 2),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
// END OF FILE

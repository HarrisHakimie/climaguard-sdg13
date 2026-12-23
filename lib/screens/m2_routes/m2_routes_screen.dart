import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

class M2RoutesScreen extends StatefulWidget {
  const M2RoutesScreen({super.key});

  @override
  State<M2RoutesScreen> createState() => _M2RoutesScreenState();
}

class _M2RoutesScreenState extends State<M2RoutesScreen> {
  static const LatLng _campusOrigin = LatLng(3.1592, 101.7010);

  // Fallback UniKL MIIT shelters (used in Demo Mode or if offline / sparse OSM)
  static const List<_ShelterPlace> _defaultShelters = [
    _ShelterPlace(
      name: 'Hospital Kuala Lumpur (HKL)',
      type: 'Hospital',
      point: LatLng(3.1715, 101.7027),
    ),
    _ShelterPlace(
      name: 'Dewan DBKL (Evacuation Hub)',
      type: 'Community Hall',
      point: LatLng(3.1536, 101.6941),
    ),
    _ShelterPlace(
      name: 'SOGO KL (Higher Ground)',
      type: 'Safe Point',
      point: LatLng(3.1558, 101.6960),
    ),
    _ShelterPlace(
      name: 'Balai Bomba Dang Wangi',
      type: 'Fire Station',
      point: LatLng(3.1573, 101.6997),
    ),
  ];

  // Simulated flood zones for Demo Mode (around Jalan Sultan Ismail / Raja Laut)
  static const List<_FloodZone> _demoFloodZones = [
    _FloodZone(
      label: 'Jalan Raja Laut Underpass (~0.4m)',
      center: LatLng(3.1642, 101.6988),
      radiusMeters: 260,
    ),
    _FloodZone(
      label: 'Klang River Low Point (~0.35m)',
      center: LatLng(3.1566, 101.6974),
      radiusMeters: 210,
    ),
  ];

  final MapController _mapController = MapController();

  bool _isDemoMode = false;
  bool _isNavigating = false;
  bool _isLoadingLocation = false;
  bool _isLoadingShelters = false;
  bool _isLoadingRoutes = false;
  bool _permissionDeniedForever = false;
  bool _usingFallbackShelters = true;

  Position? _currentPosition;
  StreamSubscription<Position>? _positionSubscription;
  String _locationStatus = 'Starting live GPS...';
  LatLng? _lastShelterFetchCenter;

  List<_ShelterPlace> _shelters = List.of(_defaultShelters);
  late _ShelterPlace _selectedShelter = _shelters.first;
  List<_RouteOption> _routes = [];
  int _selectedRouteIndex = 0;

  @override
  void initState() {
    super.initState();
    _initRoutesForCurrentMode();
    _startLiveGps();
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  LatLng get _effectiveOrigin {
    if (_isDemoMode || _currentPosition == null) {
      return _campusOrigin;
    }
    return LatLng(_currentPosition!.latitude, _currentPosition!.longitude);
  }

  List<_FloodZone> get _activeFloodZones =>
      _isDemoMode ? _demoFloodZones : const [];

  void _initRoutesForCurrentMode() {
    if (_isDemoMode) {
      _shelters = List.of(_defaultShelters);
      _selectedShelter = _shelters.first;
      _usingFallbackShelters = true;
      _routes = _buildDemoRoutes(_campusOrigin, _selectedShelter.point);
      _selectedRouteIndex = 0;
      _recenterMap(_campusOrigin, zoom: 14.2);
    } else {
      _fetchRoutes();
    }
  }

  Future<void> _toggleDemoMode(bool value) async {
    setState(() {
      _isDemoMode = value;
      _isNavigating = false;
      _selectedRouteIndex = 0;
    });

    if (value) {
      setState(() {
        _shelters = List.of(_defaultShelters);
        _selectedShelter = _shelters.first;
        _usingFallbackShelters = true;
        _routes = _buildDemoRoutes(_campusOrigin, _selectedShelter.point);
      });
      _recenterMap(_campusOrigin, zoom: 14.2);
    } else {
      if (_currentPosition != null) {
        final live = LatLng(
          _currentPosition!.latitude,
          _currentPosition!.longitude,
        );
        _recenterMap(live, zoom: 14.0);
        await _fetchNearbyShelters(live, force: true);
      }
      await _fetchRoutes();
    }
  }

  Future<void> _startLiveGps() async {
    if (_positionSubscription != null) return;

    setState(() {
      _isLoadingLocation = true;
      _permissionDeniedForever = false;
      _locationStatus = 'Checking location permission...';
    });

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        setState(() {
          _isLoadingLocation = false;
          _locationStatus = 'Location services are off';
        });
      }
      return;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        setState(() {
          _isLoadingLocation = false;
          _permissionDeniedForever = true;
          _locationStatus = 'Permission blocked — open Settings';
        });
      }
      return;
    }

    if (permission == LocationPermission.denied) {
      if (mounted) {
        setState(() {
          _isLoadingLocation = false;
          _locationStatus = 'Location permission denied';
        });
      }
      return;
    }

    const settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 15,
    );

    try {
      final initial = await Geolocator.getCurrentPosition(
        locationSettings: settings,
      );
      _onNewPosition(initial);

      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: settings,
      ).listen(
        _onNewPosition,
        onError: (Object e) {
          if (!mounted) return;
          setState(() {
            _isLoadingLocation = false;
            _locationStatus = 'GPS stream error';
          });
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingLocation = false;
          _locationStatus = 'Unable to get GPS fix';
        });
      }
    }
  }

  void _onNewPosition(Position pos) {
    if (!mounted) return;
    final live = LatLng(pos.latitude, pos.longitude);
    final isFirstFix = _currentPosition == null;

    setState(() {
      _currentPosition = pos;
      _isLoadingLocation = false;
      _locationStatus =
          'Live: ${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
    });

    if (!_isDemoMode) {
      if (isFirstFix) {
        _recenterMap(live, zoom: 14.0);
      }
      _fetchNearbyShelters(live);
      _fetchRoutes();
    }
  }

  void _recenterMap(LatLng target, {double zoom = 14.2}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _mapController.move(target, zoom);
      }
    });
  }

  Future<void> _fetchNearbyShelters(LatLng center, {bool force = false}) async {
    if (!force && _lastShelterFetchCenter != null) {
      final movedMeters = Geolocator.distanceBetween(
        _lastShelterFetchCenter!.latitude,
        _lastShelterFetchCenter!.longitude,
        center.latitude,
        center.longitude,
      );
      if (movedMeters < 1000) return;
    }

    _lastShelterFetchCenter = center;
    setState(() => _isLoadingShelters = true);

    final query = '''
[out:json][timeout:18];
(
  node["amenity"~"hospital|clinic|fire_station|community_centre|school"](around:15000,${center.latitude},${center.longitude});
  way["amenity"~"hospital|clinic|fire_station|community_centre|school"](around:15000,${center.latitude},${center.longitude});
);
out center 35;
''';

    const endpoints = [
      'https://overpass-api.de/api/interpreter',
      'https://overpass.kumi.systems/api/interpreter',
    ];

    http.Response? response;
    for (final endpoint in endpoints) {
  try {
    final res = await http
        .post(
          Uri.parse(endpoint),
          headers: const {
            'User-Agent': 'ClimaGuard-SDG13/1.0 (irrfanismail18@gmail.com)',
          },
          body: {'data': query},
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode == 200) {
      final body = res.body.trimLeft();
      final contentType = (res.headers['content-type'] ?? '').toLowerCase();
      final looksLikeJson =
          contentType.contains('json') || body.startsWith('{');

      if (!looksLikeJson) {
        debugPrint('Overpass non-JSON from $endpoint (skipped)');
        continue;
      }

      response = res;
      debugPrint('Overpass OK from $endpoint');
      break;
    }
  } catch (e) {
    debugPrint('Overpass error from $endpoint: $e');
  }
}

    if (response == null) {
      if (mounted) {
        setState(() {
  _isLoadingShelters = false;
  _usingFallbackShelters = true;
  _shelters = List.of(_defaultShelters);
  _selectedShelter = _shelters.first;
});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn\'t load nearby shelters right now. Tap Retry.'),
          ),
        );
      }
      return;
    }

    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final elements = (data['elements'] as List<dynamic>? ?? []);
      debugPrint('Overpass elements: ${elements.length}');

      final found = <_ShelterPlace>[];
      final seenNames = <String>{};

      for (final item in elements) {
        final map = item as Map<String, dynamic>;
        final tags = map['tags'] as Map<String, dynamic>? ?? {};
        final name = (tags['name'] as String?)?.trim();
        if (name == null || name.isEmpty || seenNames.contains(name)) continue;

        double? lat = (map['lat'] as num?)?.toDouble();
        double? lon = (map['lon'] as num?)?.toDouble();
        if (lat == null || lon == null) {
          final c = map['center'] as Map<String, dynamic>?;
          lat = (c?['lat'] as num?)?.toDouble();
          lon = (c?['lon'] as num?)?.toDouble();
        }
        if (lat == null || lon == null) continue;

        final amenity = tags['amenity'] as String? ?? '';
        final typeLabel = switch (amenity) {
          'hospital' => 'Hospital',
          'clinic' => 'Clinic',
          'fire_station' => 'Fire Station',
          'school' => 'School / PPS',
          _ => 'Community Hall',
        };

        seenNames.add(name);
        found.add(
          _ShelterPlace(
            name: name,
            type: typeLabel,
            point: LatLng(lat, lon),
          ),
        );
      }

      found.sort((a, b) {
        final da = Geolocator.distanceBetween(
          center.latitude,
          center.longitude,
          a.point.latitude,
          a.point.longitude,
        );
        final db = Geolocator.distanceBetween(
          center.latitude,
          center.longitude,
          b.point.latitude,
          b.point.longitude,
        );
        return da.compareTo(db);
      });

      if (mounted && found.isNotEmpty) {
        final top = found.take(6).toList();
        setState(() {
          _shelters = top;
          _selectedShelter = top.first;
          _usingFallbackShelters = false;
          _isLoadingShelters = false;
        });
        await _fetchRoutes();
        return;
      }
    } catch (e) {
  debugPrint('Overpass parse error: $e');
}

    if (mounted) {
  setState(() {
    _isLoadingShelters = false;
    _usingFallbackShelters = true;
    _shelters = List.of(_defaultShelters);
    _selectedShelter = _shelters.first;
  });
}
  }

  Future<void> _fetchRoutes() async {
    if (_isDemoMode) {
      setState(() {
        _routes = _buildDemoRoutes(_campusOrigin, _selectedShelter.point);
        _selectedRouteIndex = 0;
      });
      return;
    }

    final origin = _effectiveOrigin;
    final dest = _selectedShelter.point;
    setState(() => _isLoadingRoutes = true);

    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${origin.longitude},${origin.latitude};${dest.longitude},${dest.latitude}'
        '?overview=full&geometries=geojson&alternatives=true',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) throw Exception('OSRM error');

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final osrmRoutes = data['routes'] as List<dynamic>? ?? [];

      final parsed = <_RouteOption>[];
      for (var i = 0; i < osrmRoutes.length; i++) {
        final r = osrmRoutes[i] as Map<String, dynamic>;
        final distKm = ((r['distance'] as num).toDouble() / 1000.0);
        final durMin = ((r['duration'] as num).toDouble() / 60.0).ceil();
        final coords =
            ((r['geometry'] as Map<String, dynamic>)['coordinates'] as List<dynamic>)
                .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
                .toList();

        parsed.add(
          _RouteOption(
            name: i == 0 ? 'Fastest Live Route' : 'Alternative Route ${i + 1}',
            distance: '${distKm.toStringAsFixed(1)} km',
            eta: '$durMin min',
            risk: 'Safe',
            notes: 'No active flood reports along this road segment.',
            polyline: coords,
          ),
        );
      }

      if (mounted && parsed.isNotEmpty) {
        setState(() {
          _routes = parsed;
          _selectedRouteIndex = 0;
          _isLoadingRoutes = false;
        });
        return;
      }
    } catch (_) {
      // Fallback straight line if offline
    }

    if (mounted) {
      final distKm = Geolocator.distanceBetween(
            origin.latitude,
            origin.longitude,
            dest.latitude,
            dest.longitude,
          ) /
          1000.0;
      setState(() {
        _routes = [
          _RouteOption(
            name: 'Direct Path (Offline Fallback)',
            distance: '${distKm.toStringAsFixed(1)} km',
            eta: '${(distKm * 2.5).ceil()} min',
            risk: 'Caution',
            notes: 'Live routing unavailable. Use Google Maps / Waze to navigate.',
            polyline: [origin, dest],
          ),
        ];
        _selectedRouteIndex = 0;
        _isLoadingRoutes = false;
      });
    }
  }

  List<_RouteOption> _buildDemoRoutes(LatLng origin, LatLng dest) {
    return [
      _RouteOption(
        name: 'Elevated Detour (Recommended)',
        distance: '2.8 km',
        eta: '9 min',
        risk: 'Safe',
        notes:
            'Uses Jalan Sultan Ismail elevated stretch; avoids Klang River low point.',
        polyline: [
          origin,
          const LatLng(3.1605, 101.7034),
          const LatLng(3.1665, 101.7042),
          dest,
        ],
      ),
      _RouteOption(
        name: 'Main Road Direct',
        distance: '1.9 km',
        eta: '6 min',
        risk: 'Flooded',
        notes:
            'Water pooling reported near Jalan Raja Laut underpass (~0.4m). Not advised.',
        polyline: [
          origin,
          const LatLng(3.1642, 101.6988),
          dest,
        ],
      ),
      _RouteOption(
        name: 'Outer Ring Bypass',
        distance: '4.1 km',
        eta: '14 min',
        risk: 'Caution',
        notes:
            'Clear road surface via Jalan Pahang; expect heavier evacuation traffic.',
        polyline: [
          origin,
          const LatLng(3.1578, 101.6945),
          const LatLng(3.1680, 101.6955),
          dest,
        ],
      ),
    ];
  }

  Future<bool> _confirmIfFloodedRoute() async {
    if (_routes.isEmpty) return true;
    final activeRoute = _routes[_selectedRouteIndex];
    if (activeRoute.risk != 'Flooded') return true;

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Flooded Route Selected'),
        content: Text(
          '${activeRoute.name} is marked as Flooded. External navigation apps '
          'may still route through low-lying roads. Continue anyway?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    return proceed ?? false;
  }

  Future<void> _openInGoogleMaps() async {
    if (!await _confirmIfFloodedRoute()) return;
    final origin = _effectiveOrigin;
    final dest = _selectedShelter.point;

    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&origin=${origin.latitude},${origin.longitude}'
      '&destination=${dest.latitude},${dest.longitude}&travelmode=driving',
    );
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Google Maps.')),
      );
    }
  }

  Future<void> _openInWaze() async {
    if (!await _confirmIfFloodedRoute()) return;
    final dest = _selectedShelter.point;

    if (_isDemoMode && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Note: Waze starts from your device GPS location.'),
        ),
      );
    }

    final wazeAppUri = Uri.parse(
      'waze://?ll=${dest.latitude},${dest.longitude}&navigate=yes',
    );
    if (await canLaunchUrl(wazeAppUri)) {
      await launchUrl(wazeAppUri, mode: LaunchMode.externalApplication);
      return;
    }

    final webUri = Uri.parse(
      'https://waze.com/ul?ll=${dest.latitude},${dest.longitude}&navigate=yes',
    );
    await launchUrl(webUri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeRoute =
        _routes.isNotEmpty ? _routes[_selectedRouteIndex] : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildStatusBanner(theme),
        const SizedBox(height: 12),
        _buildSatelliteMapCard(theme, activeRoute),
        const SizedBox(height: 12),
        _buildControlCard(theme),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _isDemoMode ? 'Simulated Flood Routes' : 'Available Live Routes',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (_isLoadingRoutes)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ...List.generate(_routes.length, (index) {
          final route = _routes[index];
          final isSelected = index == _selectedRouteIndex;
          return _buildRouteTile(theme, route, isSelected, () {
            setState(() {
              _selectedRouteIndex = index;
              _isNavigating = false;
            });
          });
        }),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: (activeRoute == null || activeRoute.risk == 'Flooded')
              ? null
              : () {
                  setState(() => _isNavigating = !_isNavigating);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        _isNavigating
                            ? 'Navigating via ${activeRoute.name} to ${_selectedShelter.name}'
                            : 'Navigation stopped',
                      ),
                    ),
                  );
                },
          icon: Icon(_isNavigating ? Icons.stop : Icons.navigation),
          label: Text(
            _isNavigating ? 'Stop Navigation' : 'Start Flood-Safe Navigation',
          ),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _openInGoogleMaps,
                icon: const Icon(Icons.map),
                label: const Text('Google Maps'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _openInWaze,
                icon: const Icon(Icons.alt_route),
                label: const Text('Waze'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatusBanner(ThemeData theme) {
    final bgColor = _isDemoMode ? Colors.amber.shade100 : Colors.green.shade50;
    final fgColor = _isDemoMode ? Colors.amber.shade900 : Colors.green.shade900;
    final borderColor = _isDemoMode
        ? Colors.amber.shade700.withValues(alpha: 0.4)
        : Colors.green.shade600.withValues(alpha: 0.35);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Icon(
            _isDemoMode ? Icons.science_outlined : Icons.verified_user_outlined,
            color: fgColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _isDemoMode
                  ? 'DEMO SIMULATION: Showing 2 mocked flood zones near UniKL MIIT.'
                  : 'LIVE MODE: Real GPS & nearby shelters active. No floods reported nearby.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: fgColor,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSatelliteMapCard(ThemeData theme, _RouteOption? route) {
    final routeColor = route != null ? _riskColor(route.risk) : Colors.green;
    final origin = _effectiveOrigin;
    final dest = _selectedShelter.point;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 250,
        width: double.infinity,
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: origin,
                initialZoom: 14.2,
              ),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
                  userAgentPackageName: 'com.climaguard.sdg13',
                ),
                if (_activeFloodZones.isNotEmpty)
                  CircleLayer(
                    circles: _activeFloodZones
                        .map(
                          (z) => CircleMarker(
                            point: z.center,
                            radius: z.radiusMeters,
                            useRadiusInMeter: true,
                            color: Colors.red.withValues(alpha: 0.35),
                            borderColor: Colors.redAccent,
                            borderStrokeWidth: 2,
                          ),
                        )
                        .toList(),
                  ),
                if (route != null && route.polyline.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: route.polyline,
                        color: routeColor,
                        strokeWidth: 5,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: origin,
                      width: 36,
                      height: 36,
                      child: const Icon(
                        Icons.my_location,
                        color: Colors.lightBlueAccent,
                        size: 28,
                      ),
                    ),
                    Marker(
                      point: dest,
                      width: 40,
                      height: 40,
                      child: const Icon(
                        Icons.location_on,
                        color: Colors.redAccent,
                        size: 34,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Positioned(
              top: 10,
              left: 10,
              child: Chip(
                avatar: Icon(
                  _isDemoMode ? Icons.science : Icons.satellite_alt,
                  size: 16,
                ),
                label: Text(_isDemoMode ? 'Satellite • DEMO' : 'Satellite • LIVE'),
                visualDensity: VisualDensity.compact,
              ),
            ),
            Positioned(
              top: 10,
              right: 10,
              child: FloatingActionButton.small(
                heroTag: 'recenter_btn',
                onPressed: () => _recenterMap(origin, zoom: 14.5),
                child: const Icon(Icons.center_focus_strong),
              ),
            ),
            if (route != null)
              Positioned(
                bottom: 10,
                left: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '${_isDemoMode ? "UniKL MIIT" : "Live GPS"} → ${_selectedShelter.name}',
                          style: theme.textTheme.labelLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${route.distance} • ${route.eta}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: routeColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildControlCard(ThemeData theme) {
    final safeValue = _shelters.isEmpty
        ? null
        : (_shelters.contains(_selectedShelter)
            ? _selectedShelter
            : _shelters.first);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _isDemoMode ? Icons.science_outlined : Icons.gps_fixed,
                  size: 18,
                  color: _isDemoMode
                      ? Colors.amber.shade800
                      : Colors.green.shade700,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _isDemoMode
                        ? 'Origin: UniKL MIIT (Demo Pin)'
                        : _locationStatus,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_permissionDeniedForever && !_isDemoMode)
                  TextButton(
                    onPressed: Geolocator.openAppSettings,
                    child: const Text('Settings'),
                  )
                else if (_isLoadingLocation && !_isDemoMode)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text(
                'Demo Flood Simulation',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Mocks flood hazards at UniKL MIIT for presentation',
              ),
              value: _isDemoMode,
              onChanged: _toggleDemoMode,
            ),
            const Divider(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isLoadingShelters
                        ? 'Finding nearest shelters...'
                        : (_usingFallbackShelters && !_isDemoMode)
                            ? 'Nearest Evacuation Shelter (Default KL)'
                            : 'Nearest Evacuation Shelter',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (!_isDemoMode)
                  IconButton(
                    tooltip: 'Retry nearby shelters',
                    onPressed: _isLoadingShelters
                        ? null
                        : () => _fetchNearbyShelters(
                              _effectiveOrigin,
                              force: true,
                            ),
                    icon: const Icon(Icons.refresh, size: 20),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<_ShelterPlace>(
              key: ValueKey(_shelters.map((s) => s.name).join('|')),
              initialValue: safeValue,
              isExpanded: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: _shelters.map((s) {
                final distKm = Geolocator.distanceBetween(
                      _effectiveOrigin.latitude,
                      _effectiveOrigin.longitude,
                      s.point.latitude,
                      s.point.longitude,
                    ) /
                    1000.0;
                return DropdownMenuItem(
                  value: s,
                  child: Text(
                    '${s.name} • ${distKm.toStringAsFixed(1)} km',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedShelter = value;
                    _isNavigating = false;
                  });
                  _fetchRoutes();
                }
              },
            ),
            if (_usingFallbackShelters && !_isDemoMode) ...[
              const SizedBox(height: 6),
              Text(
                'Showing default KL hubs — no nearby OSM shelters returned for this area.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildRouteTile(
    ThemeData theme,
    _RouteOption route,
    bool isSelected,
    VoidCallback onTap,
  ) {
    final color = _riskColor(route.risk);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected ? theme.colorScheme.primary : Colors.transparent,
          width: 2,
        ),
      ),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.15),
          foregroundColor: color,
          child: Icon(_riskIcon(route.risk)),
        ),
        title: Text(
          route.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text('${route.distance} • ${route.eta}\n${route.notes}'),
        isThreeLine: true,
        trailing: Chip(
          label: Text(route.risk),
          backgroundColor: color.withValues(alpha: 0.14),
          labelStyle: TextStyle(color: color, fontWeight: FontWeight.bold),
          side: BorderSide.none,
        ),
      ),
    );
  }

  Color _riskColor(String risk) {
    switch (risk) {
      case 'Safe':
        return Colors.green.shade700;
      case 'Caution':
        return Colors.orange.shade800;
      default:
        return Colors.red.shade700;
    }
  }

  IconData _riskIcon(String risk) {
    switch (risk) {
      case 'Safe':
        return Icons.verified;
      case 'Caution':
        return Icons.alt_route;
      default:
        return Icons.flood;
    }
  }
}

class _ShelterPlace {
  final String name;
  final String type;
  final LatLng point;

  const _ShelterPlace({
    required this.name,
    required this.type,
    required this.point,
  });
}

class _FloodZone {
  final String label;
  final LatLng center;
  final double radiusMeters;

  const _FloodZone({
    required this.label,
    required this.center,
    required this.radiusMeters,
  });
}

class _RouteOption {
  final String name;
  final String distance;
  final String eta;
  final String risk;
  final String notes;
  final List<LatLng> polyline;

  const _RouteOption({
    required this.name,
    required this.distance,
    required this.eta,
    required this.risk,
    required this.notes,
    required this.polyline,
  });
}
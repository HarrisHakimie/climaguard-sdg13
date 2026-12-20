import 'dart:async';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

class M2RoutesScreen extends StatefulWidget {
  const M2RoutesScreen({super.key});

  @override
  State<M2RoutesScreen> createState() => _M2RoutesScreenState();
}

class _M2RoutesScreenState extends State<M2RoutesScreen> {
  static const ({double lat, double lng}) _campusOriginCoords = (
    lat: 3.1592,
    lng: 101.7010,
  );

  static const Map<String, ({double lat, double lng})> _destinationCoords = {
    'Hospital Kuala Lumpur (HKL)': (lat: 3.1715, lng: 101.7027),
    'Dewan DBKL (Evacuation Hub)': (lat: 3.1536, lng: 101.6941),
    'SOGO KL (Higher Ground)': (lat: 3.1558, lng: 101.6960),
    'Balai Bomba Dang Wangi': (lat: 3.1573, lng: 101.6997),
  };

  String _selectedOrigin = 'Current Location';
  String _selectedDestination = 'Hospital Kuala Lumpur (HKL)';
  int _selectedRouteIndex = 0;

  late final List<String> _destinations = _destinationCoords.keys.toList();

  final List<_RouteOption> _routes = const [
    _RouteOption(
      name: 'Elevated Detour (Recommended)',
      distance: '2.8 km',
      eta: '9 min',
      risk: 'Safe',
      hazardsAvoided: 2,
      notes: 'Uses Jalan Sultan Ismail elevated stretch; avoids Klang River low point.',
    ),
    _RouteOption(
      name: 'Main Road Direct',
      distance: '1.9 km',
      eta: '6 min',
      risk: 'Flooded',
      hazardsAvoided: 0,
      notes: 'Water pooling reported near Jalan Raja Laut underpass (~0.4m). Not advised.',
    ),
    _RouteOption(
      name: 'Outer Ring Bypass',
      distance: '4.1 km',
      eta: '14 min',
      risk: 'Caution',
      hazardsAvoided: 1,
      notes: 'Clear road surface via Jalan Pahang; expect heavier evacuation traffic.',
    ),
  ];

  bool _isNavigating = false;
  Position? _currentPosition;
  StreamSubscription<Position>? _positionSubscription;
  String _locationStatus = 'Tap GPS to fetch live location';
  bool _isLoadingLocation = false;
  bool _permissionDeniedForever = false;

  @override
  void dispose() {
    _positionSubscription?.cancel();
    super.dispose();
  }

  Future<void> _toggleLiveGps() async {
    if (_positionSubscription != null) {
      await _positionSubscription?.cancel();
      _positionSubscription = null;
      if (mounted) {
        setState(() => _locationStatus = 'Live GPS paused');
      }
      return;
    }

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
          _locationStatus = 'Permission blocked — open settings';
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
      distanceFilter: 10,
    );

    try {
      final initial = await Geolocator.getCurrentPosition(
        locationSettings: settings,
      );
      if (mounted) {
        setState(() {
          _currentPosition = initial;
          _isLoadingLocation = false;
          _locationStatus =
              '${initial.latitude.toStringAsFixed(5)}, ${initial.longitude.toStringAsFixed(5)}';
        });
      }

      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: settings,
      ).listen(
        (pos) {
          if (!mounted) return;
          setState(() {
            _currentPosition = pos;
            _locationStatus =
                '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
          });
        },
        onError: (Object e) {
          if (!mounted) return;
          setState(() {
            _isLoadingLocation = false;
            _locationStatus = 'GPS stream error: $e';
          });
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoadingLocation = false;
          _locationStatus = 'GPS error: $e';
        });
      }
    }
  }

  Future<bool> _confirmIfFloodedRoute() async {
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

  ({double lat, double lng})? _effectiveOrigin() {
    if (_selectedOrigin == 'UniKL MIIT Gate') {
      return _campusOriginCoords;
    }
    final pos = _currentPosition;
    if (pos != null) return (lat: pos.latitude, lng: pos.longitude);
    return null;
  }

  Future<void> _openInGoogleMaps() async {
    if (!await _confirmIfFloodedRoute()) return;

    final dest = _destinationCoords[_selectedDestination];
    if (dest == null) return;

    final origin = _effectiveOrigin();
    final uri = origin != null
        ? Uri.parse(
            'https://www.google.com/maps/dir/?api=1'
            '&origin=${origin.lat},${origin.lng}'
            '&destination=${dest.lat},${dest.lng}&travelmode=driving',
          )
        : Uri.parse(
            'https://www.google.com/maps/dir/?api=1'
            '&destination=${dest.lat},${dest.lng}&travelmode=driving',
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

    final dest = _destinationCoords[_selectedDestination];
    if (dest == null) return;

    if (_selectedOrigin == 'UniKL MIIT Gate' && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Note: Waze starts from your device GPS location.'),
        ),
      );
    }

    final wazeAppUri = Uri.parse(
      'waze://?ll=${dest.lat},${dest.lng}&navigate=yes',
    );
    if (await canLaunchUrl(wazeAppUri)) {
      await launchUrl(wazeAppUri, mode: LaunchMode.externalApplication);
      return;
    }

    final webUri = Uri.parse(
      'https://waze.com/ul?ll=${dest.lat},${dest.lng}&navigate=yes',
    );
    final launched =
        await launchUrl(webUri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Waze.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activeRoute = _routes[_selectedRouteIndex];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildHazardBanner(theme),
        const SizedBox(height: 12),
        _buildMapCard(theme, activeRoute),
        const SizedBox(height: 12),
        _buildRouteSelectorCard(theme),
        const SizedBox(height: 12),
        Text(
          'Available Routes',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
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
          onPressed: activeRoute.risk == 'Flooded'
              ? null
              : () {
                  setState(() => _isNavigating = !_isNavigating);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        _isNavigating
                            ? 'Navigating via ${activeRoute.name} to $_selectedDestination'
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

  Widget _buildHazardBanner(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.shade100,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade700.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: Colors.amber.shade900),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '2 active flood zones near UniKL MIIT • Auto-rerouting prioritizes elevated roads.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.amber.shade900,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapCard(ThemeData theme, _RouteOption route) {
    final routeColor = _riskColor(route.risk);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          SizedBox(
            height: 210,
            width: double.infinity,
            child: CustomPaint(
              painter: _FloodMapPainter(routeColor: routeColor),
              child: Stack(
                children: [
                  Positioned(
                    top: 10,
                    left: 10,
                    child: Chip(
                      avatar: const Icon(Icons.layers, size: 16),
                      label: const Text('Flood Overlay: ON'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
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
                              '$_selectedOrigin → $_selectedDestination',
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
          ),
        ],
      ),
    );
  }

  Widget _buildRouteSelectorCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.my_location, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text('From: $_selectedOrigin')),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _selectedOrigin = _selectedOrigin == 'Current Location'
                          ? 'UniKL MIIT Gate'
                          : 'Current Location';
                    });
                  },
                  child: const Text('Switch'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.gps_fixed, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _locationStatus,
                    style: theme.textTheme.bodySmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_permissionDeniedForever)
                  TextButton(
                    onPressed: Geolocator.openAppSettings,
                    child: const Text('Settings'),
                  )
                else
                  OutlinedButton(
                    onPressed: _isLoadingLocation ? null : _toggleLiveGps,
                    child: Text(
                      _positionSubscription != null ? 'Stop GPS' : 'Live GPS',
                    ),
                  ),
              ],
            ),
            const Divider(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _selectedDestination,
              decoration: const InputDecoration(
                labelText: 'Destination / Evacuation Shelter',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: _destinations
                  .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _selectedDestination = value);
                }
              },
            ),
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

class _RouteOption {
  final String name;
  final String distance;
  final String eta;
  final String risk;
  final int hazardsAvoided;
  final String notes;

  const _RouteOption({
    required this.name,
    required this.distance,
    required this.eta,
    required this.risk,
    required this.hazardsAvoided,
    required this.notes,
  });
}

class _FloodMapPainter extends CustomPainter {
  final Color routeColor;

  const _FloodMapPainter({required this.routeColor});

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()..color = const Color(0xFFE7EFEA);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final roadPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 6
      ..style = PaintingStyle.stroke;

    for (double y = 40; y < size.height; y += 52) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), roadPaint);
    }
    for (double x = 50; x < size.width; x += 80) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), roadPaint);
    }

    final hazardPaint = Paint()
      ..color = Colors.blue.withValues(alpha: 0.28)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(size.width * 0.48, size.height * 0.52), 34, hazardPaint);
    canvas.drawCircle(Offset(size.width * 0.72, size.height * 0.30), 24, hazardPaint);

    final routePaint = Paint()
      ..color = routeColor
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final path = Path()
      ..moveTo(size.width * 0.14, size.height * 0.72)
      ..lineTo(size.width * 0.28, size.height * 0.28)
      ..lineTo(size.width * 0.62, size.height * 0.28)
      ..lineTo(size.width * 0.84, size.height * 0.56);
    canvas.drawPath(path, routePaint);

    canvas.drawCircle(
      Offset(size.width * 0.14, size.height * 0.72),
      8,
      Paint()..color = Colors.blue.shade700,
    );
    canvas.drawCircle(
      Offset(size.width * 0.84, size.height * 0.56),
      8,
      Paint()..color = Colors.red.shade700,
    );
  }

  @override
  bool shouldRepaint(covariant _FloodMapPainter oldDelegate) =>
      oldDelegate.routeColor != routeColor;
}
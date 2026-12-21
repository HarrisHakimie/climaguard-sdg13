import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import 'm4_map_embed_stub.dart'
    if (dart.library.js_interop) 'm4_map_embed_web.dart';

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
  final String mapsQuery;

  const FrontlinerUnit({
    required this.name,
    required this.agency,
    required this.role,
    required this.hotline,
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
  DateTime lastSynced;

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
    required this.lastSynced,
  });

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
  Position? _currentPosition;
  String _locationLabel = 'Using Ampang Jaya fallback • Tap Refresh GPS';
  bool _isLocating = false;

  // Standby mode: false so occupancy stays at 0 unless user enables demo simulation.
  bool _liveFeedEnabled = false;
  Timer? _feedTimer;
  final Random _rng = Random();

  String _searchQuery = '';
  ShelterStatus? _statusFilter;
  FrontlinerAgency _agencyFilter = FrontlinerAgency.all;
  String? _expandedMapId;

  static const List<FrontlinerUnit> _frontliners = [
    FrontlinerUnit(
      name: 'IPD Ampang Jaya (PDRM)',
      agency: FrontlinerAgency.pdrm,
      role: 'Traffic control, perimeter security & evacuation escort',
      hotline: '03-4289 7222',
      mapsQuery: 'Ibu Pejabat Polis Daerah Ampang Jaya, Selangor',
    ),
    FrontlinerUnit(
      name: 'Balai Bomba & Penyelamat Ampang',
      agency: FrontlinerAgency.bomba,
      role: 'Water rescue, flood extraction & hazard assessment',
      hotline: '03-4292 4444',
      mapsQuery: 'Balai Bomba dan Penyelamat Ampang, Selangor',
    ),
    FrontlinerUnit(
      name: 'APM Daerah Hulu Langat / Ampang',
      agency: FrontlinerAgency.apm,
      role: 'Shelter setup, logistics & rapid response',
      hotline: '03-4296 8100',
      mapsQuery: 'Angkatan Pertahanan Awam Ampang Jaya, Selangor',
    ),
    FrontlinerUnit(
      name: 'JKM Daerah Hulu Langat',
      agency: FrontlinerAgency.jkm,
      role: 'Evacuee registration, welfare kits & relief food',
      hotline: '03-8733 2100',
      mapsQuery: 'Pejabat Kebajikan Masyarakat Daerah Hulu Langat',
    ),
    FrontlinerUnit(
      name: 'PKD Hulu Langat (KKM)',
      agency: FrontlinerAgency.kkm,
      role: 'First aid, triage & sanitation monitoring',
      hotline: '03-8736 2322',
      mapsQuery: 'Pejabat Kesihatan Daerah Hulu Langat',
    ),
  ];

  late final List<ReliefShelter> _shelters = [
    ReliefShelter(
      id: 'SH-01',
      name: 'Dewan Komuniti Ampang Jaya',
      district: 'Ampang Jaya, Selangor',
      latitude: 3.1478,
      longitude: 101.7618,
      capacity: 350,
      occupied: 0,
      contactPhone: '03-4296 8100',
      agencies: const [
        FrontlinerAgency.pdrm,
        FrontlinerAgency.bomba,
        FrontlinerAgency.apm,
        FrontlinerAgency.jkm,
        FrontlinerAgency.kkm,
      ],
      status: ShelterStatus.open,
      lastSynced: DateTime.now(),
    ),
    ReliefShelter(
      id: 'SH-02',
      name: 'SK Taman Kosas Relief Hall',
      district: 'Ampang, Selangor',
      latitude: 3.1364,
      longitude: 101.7732,
      capacity: 220,
      occupied: 0,
      contactPhone: '03-4256 3120',
      agencies: const [
        FrontlinerAgency.pdrm,
        FrontlinerAgency.apm,
        FrontlinerAgency.jkm,
      ],
      status: ShelterStatus.open,
      lastSynced: DateTime.now(),
    ),
    ReliefShelter(
      id: 'SH-03',
      name: 'Kompleks Sukan Pandan Indah',
      district: 'Pandan Indah, Selangor',
      latitude: 3.1287,
      longitude: 101.7586,
      capacity: 400,
      occupied: 0,
      contactPhone: '03-9200 4410',
      agencies: const [
        FrontlinerAgency.pdrm,
        FrontlinerAgency.bomba,
        FrontlinerAgency.kkm,
      ],
      status: ShelterStatus.open,
      lastSynced: DateTime.now(),
    ),
    ReliefShelter(
      id: 'SH-04',
      name: 'Pusat Pemindahan Keramat AU2',
      district: 'Setiawangsa, KL',
      latitude: 3.1731,
      longitude: 101.7412,
      capacity: 280,
      occupied: 0,
      contactPhone: '03-4251 9088',
      agencies: const [
        FrontlinerAgency.pdrm,
        FrontlinerAgency.bomba,
        FrontlinerAgency.apm,
        FrontlinerAgency.jkm,
      ],
      status: ShelterStatus.open,
      lastSynced: DateTime.now(),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _fetchLiveLocation();
  }

  @override
  void dispose() {
    _feedTimer?.cancel();
    super.dispose();
  }

  void _startFeedTimer() {
    _feedTimer?.cancel();
    if (!_liveFeedEnabled) return;
    _feedTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (mounted) _syncOccupancyFeed(silent: true);
    });
  }

  void _syncOccupancyFeed({bool silent = false}) {
    setState(() {
      for (final s in _shelters) {
        final delta = _liveFeedEnabled ? _rng.nextInt(5) : 0;
        s.occupied = (s.occupied + delta).clamp(0, s.capacity);
        s.lastSynced = DateTime.now();
      }
    });
    if (!silent && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _liveFeedEnabled
                ? 'Simulated drill drift applied (standby default is 0).'
                : 'Standby check complete: 0 evacuees currently sheltered.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _resetStandbyZero() {
    _feedTimer?.cancel();
    setState(() {
      _liveFeedEnabled = false;
      for (final s in _shelters) {
        s.occupied = 0;
        s.lastSynced = DateTime.now();
      }
    });
  }

  Future<void> _fetchLiveLocation() async {
    setState(() {
      _isLocating = true;
      _locationLabel = 'Fetching live GPS location...';
    });

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() {
          _isLocating = false;
          _locationLabel = 'GPS off • Showing Ampang Jaya distances';
        });
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() {
          _isLocating = false;
          _locationLabel = 'Permission denied • Showing Ampang Jaya distances';
        });
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      setState(() {
        _currentPosition = position;
        _isLocating = false;
        _locationLabel =
            'Live GPS: ${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}';
      });
    } catch (_) {
      setState(() {
        _isLocating = false;
        _locationLabel = 'GPS unavailable • Showing Ampang Jaya distances';
      });
    }
  }

  Future<void> _openDirectionsToShelter(ReliefShelter shelter) async {
    final originLat = _currentPosition?.latitude ?? 3.1478;
    final originLng = _currentPosition?.longitude ?? 101.7618;

    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'origin': '$originLat,$originLng',
      'destination': '${shelter.latitude},${shelter.longitude}',
      'travelmode': 'driving',
    });

    await _launchExternalUri(
      uri,
      'Could not open directions for ${shelter.name}',
    );
  }

  Future<void> _openDirectionsToFrontliner(FrontlinerUnit unit) async {
    final originLat = _currentPosition?.latitude ?? 3.1478;
    final originLng = _currentPosition?.longitude ?? 101.7618;

    final uri = Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'origin': '$originLat,$originLng',
      'destination': unit.mapsQuery,
      'travelmode': 'driving',
    });

    await _launchExternalUri(
      uri,
      'Could not open directions for ${unit.name}',
    );
  }

  Future<void> _launchExternalUri(Uri uri, String errorMessage) async {
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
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

  double _distanceKm(ReliefShelter shelter) {
    final originLat = _currentPosition?.latitude ?? 3.1478;
    final originLng = _currentPosition?.longitude ?? 101.7618;
    final meters = Geolocator.distanceBetween(
      originLat,
      originLng,
      shelter.latitude,
      shelter.longitude,
    );
    return meters / 1000.0;
  }

  ShelterStatus _effectiveStatus(ReliefShelter s) {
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
    final items = _shelters.where((s) {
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

    items.sort((a, b) => _distanceKm(a).compareTo(_distanceKm(b)));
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
    final openCount =
        _shelters.where((s) => _effectiveStatus(s) == ShelterStatus.open).length;
    final totalOccupied =
        _shelters.fold<int>(0, (sum, s) => sum + s.occupied);
    final totalSlots =
        _shelters.fold<int>(0, (sum, s) => sum + s.availableSlots);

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
                      child: Text(
                        _locationLabel,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _isLocating ? null : _fetchLiveLocation,
                      icon: _isLocating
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
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _SummaryBox(
                        label: 'Status',
                        value: '$openCount / ${_shelters.length} OPEN',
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
                const SizedBox(height: 10),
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
                            ? 'Drill simulation ON (mock headcount drift)'
                            : 'Standby mode: No active disaster • 0 sheltered',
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
                      tooltip: 'Reset to 0 (Standby)',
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
          'Frontliner Units on Standby',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 128,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _frontliners.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final unit = _frontliners[index];
              final selected = _agencyFilter == unit.agency;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() {
                  _agencyFilter =
                      selected ? FrontlinerAgency.all : unit.agency;
                }),
                child: Container(
                  width: 245,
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
                        unit.name,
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
                            onPressed: () => _openDirectionsToFrontliner(unit),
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
            hintText:
                'Search shelter, area, or unit (PDRM, Bomba, APM, JKM, KKM)...',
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
        if (shelters.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: Text('No shelters match your filter.')),
            ),
          )
        else
          ...shelters.map((shelter) {
            final distance = _distanceKm(shelter);
            final status = _effectiveStatus(shelter);
            final color = _statusColor(status);
            final showMap = _expandedMapId == shelter.id;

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
                                            '${shelter.latitude.toStringAsFixed(4)}, ${shelter.longitude.toStringAsFixed(4)}',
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
                                      '${shelter.district} • ${distance.toStringAsFixed(1)} km away',
                                      style:
                                          Theme.of(context).textTheme.bodySmall,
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
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: shelter.agencies
                                .map(
                                  (a) => Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(
                                      _agencyLabel(a),
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.tonalIcon(
                              onPressed: () => _openDirectionsToShelter(shelter),
                              icon: const Icon(Icons.directions, size: 18),
                              label: Text(
                                'Get There (${distance.toStringAsFixed(1)} km)',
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
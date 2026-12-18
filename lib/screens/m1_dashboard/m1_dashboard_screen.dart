// --- IMPORTS & EXTERNAL PACKAGES ---
import 'dart:async'; // Provides Timer for the 10-second siren auto-stop
import 'dart:convert'; // Provides jsonDecode for Open-Meteo and Nominatim API payloads
import 'package:flutter/material.dart'; // Core Flutter widgets, dialogs, cards, and layout primitives
import 'package:flutter_map/flutter_map.dart'; // OpenStreetMap tile rendering, risk circle, and GPS marker
import 'package:geolocator/geolocator.dart'; // Device GPS permission checks and current coordinates
import 'package:http/http.dart' as http; // HTTP GET requests to external REST APIs
import 'package:latlong2/latlong.dart'; // LatLng coordinate container used by flutter_map
import '../../theme/app_theme.dart'; // ClimaColors palette and light/dark theme tokens
import 'siren_stub.dart' if (dart.library.js_interop) 'siren_web.dart' as siren; // Web Audio siren on web, no-op stub elsewhere

// --- ENUMS (FIXED MODES & SCENARIOS) ---
enum _ForecastMetricMode { temperature, precipitation, wind } // Tabs inside the interactive forecast card

enum _DemoScenario { live, normal, flood } // Data source chips at the top of M1

// --- DATA MODELS ---
class _HourlyForecastItem {
  final int hour24; // 0-23 hour value from Open-Meteo
  final String timeLabel; // "Now" or formatted 12-hour label ("8 PM")
  final String dayTag; // "Live", "Today", "Tmrw", or weekday name
  final int tempC; // Hourly temperature in Celsius
  final double precipMm; // Hourly rainfall in millimeters
  final int precipProb; // Hourly rain probability (0-100%)
  final double windKmh; // Hourly wind speed in km/h
  final int weatherCode; // WMO weather condition code
  final bool isCurrentHour; // Highlights the active live hour pill

  const _HourlyForecastItem({
    required this.hour24,
    required this.timeLabel,
    required this.dayTag,
    required this.tempC,
    required this.precipMm,
    required this.precipProb,
    required this.windKmh,
    required this.weatherCode,
    this.isCurrentHour = false,
  });
}

class _DailyForecastItem {
  final String dayLabel; // "Today" or weekday name
  final bool isToday; // Enables tap-to-collapse on the hourly strip
  final int minTempC; // Daily low temperature (°C)
  final int maxTempC; // Daily high temperature (°C)
  final double totalPrecipMm; // 24-hour rainfall total (mm)
  final int rainChance; // Peak daily rain probability (%)
  final int minWindKmh; // Lowest hourly wind speed for that day
  final int maxWindKmh; // Highest hourly wind speed for that day
  final int weatherCode; // WMO code for the daily weather icon

  const _DailyForecastItem({
    required this.dayLabel,
    this.isToday = false,
    required this.minTempC,
    required this.maxTempC,
    required this.totalPrecipMm,
    required this.rainChance,
    required this.minWindKmh,
    required this.maxWindKmh,
    required this.weatherCode,
  });
}

// --- MAIN DASHBOARD WIDGET (M1 ALERTS & TELEMETRY) ---
class M1DashboardScreen extends StatefulWidget {
  const M1DashboardScreen({super.key});

  @override
  State<M1DashboardScreen> createState() => _M1DashboardScreenState();
}

class _M1DashboardScreenState extends State<M1DashboardScreen> {
  final MapController _mapController = MapController(); // Controls camera centering and zoom
  final ScrollController _hourlyScrollController = ScrollController(); // Auto-scrolls to the "Now" pill

  bool _isLoading = true; // Shows spinner on refresh button while fetching
  bool _showAlertBanner = true; // Toggled by the banner 'X' close button
  String? _statusNote; // Optional GPS fallback, demo mode, or API error line

  // Alert escalation state: 0 = normal (<=50%), 1 = level warning (>50% to <80%), 2 = red alert (>=80%)
  int _lastAlertTier = 0; // Prevents duplicate pop-ups/sirens on unchanged tiers
  bool _isDialogOpen = false; // Guards against stacking multiple AlertDialogs
  Timer? _sirenTimer; // Counts down the 10-second siren duration
  bool _sirenPlaying = false; // Toggles STOP SIREN controls in banner & dialog

  _ForecastMetricMode _metricMode = _ForecastMetricMode.temperature; // Active forecast tab
  _DemoScenario _demoScenario = _DemoScenario.live; // Active data mode chip
  bool _expandTodayHourly = true; // Expands/collapses the hourly timeline strip

  LatLng _currentLatLng = const LatLng(3.1167, 101.8167); // Default Hulu Langat fallback coordinates
  String _locationLabel = 'Detecting device location...'; // Header location string
  String _shortAreaName = 'Hulu Langat'; // Hero card area heading

  double _temperatureC = 0.0; // Current air temperature (°C)
  double _feelsLikeC = 0.0; // Apparent temperature (°C)
  int _humidityPct = 0; // Relative humidity (%)
  double _uvIndex = 0.0; // Current UV Index
  double _precipitationMm = 0.0; // Current rainfall (mm)
  double _windKmh = 0.0; // Current wind speed (km/h)
  int _currentWeatherCode = 3; // WMO weather code
  int _todayHighC = 33; // Today's high (°C)
  int _todayLowC = 24; // Today's low (°C)
  int _tomorrowRainChance = 0; // Tomorrow's peak rain probability (%)

  List<_HourlyForecastItem> _timelineHours = []; // Scrollable hourly items
  int _selectedTimelineIndex = -1; // -1 = live/current slot; >=0 = manually tapped hour
  int _nowTimelineIndex = 0; // Index of the "Now" slot for auto-scroll

  List<double> _hourlyRainBars = [0.15, 0.15, 0.15, 0.15, 0.15, 0.15, 0.15, 0.15]; // Normalized telemetry bars
  List<_DailyForecastItem> _dailyRows = []; // 6-day forecast summary rows

  @override
  void initState() {
    super.initState();
    _loadLiveLocationAndWeather(); // Initial GPS + weather load on mount
  }

  @override
  void dispose() {
    _stopSiren(); // Stops audio and cancels timer when leaving the screen
    _hourlyScrollController.dispose(); // Releases scroll controller resources
    super.dispose();
  }

  void _startSirenFor10Seconds() {
    _stopSiren(); // Reset any active siren before starting a new 10s cycle
    siren.startWebSiren(); // Trigger browser AudioContext siren
    if (mounted) {
      setState(() => _sirenPlaying = true);
    }
    _sirenTimer = Timer(const Duration(seconds: 10), _stopSiren); // Auto-stop after 10s
  }

  void _stopSiren() {
    _sirenTimer?.cancel();
    _sirenTimer = null;
    siren.stopWebSiren();
    if (mounted && _sirenPlaying) {
      setState(() => _sirenPlaying = false);
    }
  }

  void _evaluateRiskAlerts() {
    if (!mounted) return;
    final riskPct = _calculatedRisk * 100;
    final nextTier = riskPct >= 80 ? 2 : (riskPct > 50 ? 1 : 0);

    if (nextTier == _lastAlertTier) return; // Only fire when crossing tiers
    _lastAlertTier = nextTier;

    if (nextTier == 0) {
      _stopSiren();
      return;
    }

    if (nextTier == 2) {
      _startSirenFor10Seconds(); // >=80%: 10-second siren + red pop-up
      _showAlertPopup(
        title: 'RED ALERT (${riskPct.round()}%)',
        message:
            'Critical flood/rain level reached (80%+). Siren active for 10 seconds. Avoid flooded roads and move to higher ground.',
        isRedAlert: true,
      );
    } else {
      _stopSiren(); // >50% to <80%: warning pop-up without siren
      _showAlertPopup(
        title: 'LEVEL WARNING (${riskPct.round()}%)',
        message:
            'Risk has risen above 50%. Monitor rainfall, drainage, and travel conditions closely.',
        isRedAlert: false,
      );
    }
  }

  void _showAlertPopup({
    required String title,
    required String message,
    required bool isRedAlert,
  }) {
    if (!mounted || _isDialogOpen) return;
    _isDialogOpen = true;

    final accent = isRedAlert ? ClimaColors.coralAlert : const Color(0xFFD9822B);

    showDialog<void>(
      context: context,
      barrierDismissible: !isRedAlert, // Red alerts require explicit acknowledgment
      builder: (dialogContext) {
        return AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Row(
            children: [
              Icon(
                isRedAlert ? Icons.gpp_bad_rounded : Icons.warning_amber_rounded,
                color: accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          content: Text(message, style: const TextStyle(fontSize: 13)),
          actions: [
            if (isRedAlert && _sirenPlaying)
              TextButton.icon(
                onPressed: () {
                  _stopSiren(); // Silence siren early
                  Navigator.of(dialogContext).pop();
                },
                icon: const Icon(Icons.volume_off_rounded, size: 18),
                label: const Text('Stop Siren'),
              ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: accent),
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Acknowledge'),
            ),
          ],
        );
      },
    ).whenComplete(() {
      _isDialogOpen = false;
    });
  }

  void _applyFallbackTelemetry(String reason) {
    final now = DateTime.now();
    _temperatureC = 29.0;
    _feelsLikeC = 32.0;
    _humidityPct = 78;
    _uvIndex = 4.0;
    _precipitationMm = 0.0;
    _windKmh = 11.0;
    _currentWeatherCode = 2;
    _todayHighC = 33;
    _todayLowC = 24;
    _tomorrowRainChance = 35;
    _hourlyRainBars = [0.15, 0.20, 0.15, 0.25, 0.20, 0.15, 0.15, 0.15];
    _nowTimelineIndex = 4;
    _selectedTimelineIndex = -1;
    _timelineHours = _buildScenarioTimeline(
      now: now,
      baseTemp: 29,
      basePrecip: 0.0,
      baseProb: 25,
      baseWind: 11.0,
      baseCode: 2,
      isHeavyRain: false,
    );
    _dailyRows = _buildScenarioDaily(
      now: now,
      minTemp: 24,
      maxTemp: 33,
      precipSum: 2.0,
      rainChance: 35,
      minWind: 5,
      maxWind: 15,
      weatherCode: 2,
      isHeavyRain: false,
    );
    _statusNote = '$reason — showing cached regional baseline.';
  }

  List<_HourlyForecastItem> _buildScenarioTimeline({
    required DateTime now,
    required int baseTemp,
    required double basePrecip,
    required int baseProb,
    required double baseWind,
    required int baseCode,
    required bool isHeavyRain,
  }) {
    final List<_HourlyForecastItem> items = [];
    for (int offset = -4; offset <= 10; offset++) {
      final dt = now.add(Duration(hours: offset));
      final isNow = offset == 0;
      final isToday =
          dt.year == now.year && dt.month == now.month && dt.day == now.day;
      final tomorrow = now.add(const Duration(days: 1));
      final isTomorrow = dt.year == tomorrow.year &&
          dt.month == tomorrow.month &&
          dt.day == tomorrow.day;

      final wave = ((offset + 4) % 3) - 1;
      final slotTemp = baseTemp + wave;
      final slotPrecip = isHeavyRain
          ? (basePrecip * (0.65 + (((offset + 5) % 4) * 0.15)))
          : basePrecip;
      final slotProb = isHeavyRain
          ? (baseProb - (offset.abs() * 2)).clamp(55, 100)
          : (baseProb + (wave * 5)).clamp(5, 35);
      final slotWind = isHeavyRain
          ? (baseWind + (wave * 4.0)).clamp(15.0, 45.0)
          : (baseWind + wave).clamp(4.0, 20.0);

      items.add(
        _HourlyForecastItem(
          hour24: dt.hour,
          timeLabel: isNow ? 'Now' : _formatHourLabel(dt.hour),
          dayTag: isNow
              ? 'Live'
              : (isToday
                  ? 'Today'
                  : (isTomorrow ? 'Tmrw' : _formatWeekday(dt.weekday))),
          tempC: slotTemp,
          precipMm: double.parse(slotPrecip.toStringAsFixed(1)),
          precipProb: slotProb,
          windKmh: slotWind,
          weatherCode: baseCode,
          isCurrentHour: isNow,
        ),
      );
    }
    return items;
  }

  List<_DailyForecastItem> _buildScenarioDaily({
    required DateTime now,
    required int minTemp,
    required int maxTemp,
    required double precipSum,
    required int rainChance,
    required int minWind,
    required int maxWind,
    required int weatherCode,
    required bool isHeavyRain,
  }) {
    final List<_DailyForecastItem> days = [];
    for (int i = 0; i < 6; i++) {
      final dt = now.add(Duration(days: i));
      final drop = isHeavyRain ? (i == 0 ? 0.0 : (i * 2.5)) : 0.0;
      days.add(
        _DailyForecastItem(
          dayLabel: i == 0 ? 'Today' : _formatWeekday(dt.weekday),
          isToday: i == 0,
          minTempC: minTemp + (i % 2),
          maxTempC: (maxTemp - drop.round()).clamp(minTemp + 2, 40),
          totalPrecipMm: isHeavyRain
              ? (precipSum - (i * 3.0)).clamp(4.0, 80.0)
              : (precipSum + (i * 0.5)),
          rainChance: isHeavyRain
              ? (rainChance - (i * 4)).clamp(50, 100)
              : (rainChance + (i * 3)).clamp(5, 40),
          minWindKmh: minWind,
          maxWindKmh: (maxWind - (i * 2)).clamp(minWind + 3, 45),
          weatherCode: weatherCode,
        ),
      );
    }
    return days;
  }

  void _applyDemoScenario(_DemoScenario scenario) {
    final now = DateTime.now();

    setState(() {
      _demoScenario = scenario;
      _showAlertBanner = true;
      _selectedTimelineIndex = -1;
      _nowTimelineIndex = 4;

      switch (scenario) {
        case _DemoScenario.live:
          _loadLiveLocationAndWeather();
          return;
        case _DemoScenario.normal:
          _temperatureC = 30.0;
          _feelsLikeC = 32.0;
          _humidityPct = 72;
          _uvIndex = 6.0;
          _precipitationMm = 0.0;
          _windKmh = 9.0;
          _currentWeatherCode = 2;
          _todayHighC = 34;
          _todayLowC = 24;
          _tomorrowRainChance = 15;
          _hourlyRainBars = [0.15, 0.15, 0.15, 0.15, 0.15, 0.15, 0.15, 0.15];
          _timelineHours = _buildScenarioTimeline(
            now: now,
            baseTemp: 30,
            basePrecip: 0.0,
            baseProb: 15,
            baseWind: 9.0,
            baseCode: 2,
            isHeavyRain: false,
          );
          _dailyRows = _buildScenarioDaily(
            now: now,
            minTemp: 24,
            maxTemp: 34,
            precipSum: 1.0,
            rainChance: 15,
            minWind: 4,
            maxWind: 12,
            weatherCode: 2,
            isHeavyRain: false,
          );
          _statusNote = 'DEMO MODE: Normal / Low Risk conditions.';
          break;
        case _DemoScenario.flood:
          _temperatureC = 25.8;
          _feelsLikeC = 27.0;
          _humidityPct = 98;
          _uvIndex = 1.0;
          _precipitationMm = 24.5;
          _windKmh = 26.0;
          _currentWeatherCode = 65;
          _todayHighC = 31;
          _todayLowC = 23;
          _tomorrowRainChance = 100;
          _hourlyRainBars = [0.45, 0.65, 0.85, 1.0, 0.90, 0.70, 0.55, 0.40];
          _timelineHours = _buildScenarioTimeline(
            now: now,
            baseTemp: 26,
            basePrecip: 24.5,
            baseProb: 98,
            baseWind: 26.0,
            baseCode: 65,
            isHeavyRain: true,
          );
          _dailyRows = _buildScenarioDaily(
            now: now,
            minTemp: 23,
            maxTemp: 31,
            precipSum: 42.0,
            rainChance: 100,
            minWind: 10,
            maxWind: 30,
            weatherCode: 65,
            isHeavyRain: true,
          );
          _statusNote = 'DEMO MODE: Flood / Heavy Rain simulation.';
          break;
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToNowPill();
      _evaluateRiskAlerts();
    });
  }

  Future<void> _loadLiveLocationAndWeather() async {
    setState(() {
      _isLoading = true;
      _statusNote = null;
      _demoScenario = _DemoScenario.live;
    });

    double lat = _currentLatLng.latitude;
    double lon = _currentLatLng.longitude;
    String? locationNote;

    // 1. GPS location & permission check
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        locationNote = 'Device GPS is off — using fallback coordinates.';
      } else {
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }

        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 8),
            ),
          );
          lat = pos.latitude;
          lon = pos.longitude;
          _currentLatLng = LatLng(lat, lon);
        } else {
          locationNote = 'Location permission denied — using fallback coordinates.';
        }
      }
    } catch (_) {
      locationNote = 'Could not lock GPS — using fallback coordinates.';
    }

    // 2. Reverse geocoding via Nominatim
    try {
      final geoUri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=$lat&lon=$lon',
      );
      final geoRes = await http.get(
        geoUri,
        headers: {'User-Agent': 'ClimaGuard-SDG13-StudentApp'},
      );
      if (geoRes.statusCode == 200) {
        final geoData = jsonDecode(geoRes.body) as Map<String, dynamic>;
        final address = (geoData['address'] as Map<String, dynamic>?) ?? {};
        final area = (address['suburb'] ??
                address['town'] ??
                address['city'] ??
                address['district'] ??
                address['county'] ??
                'Current Location')
            .toString();
        final state = (address['state'] ?? 'Malaysia').toString();
        _shortAreaName = area;
        _locationLabel = '$area • $state';
      } else {
        _shortAreaName = 'GPS Zone';
        _locationLabel =
            'GPS (${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)})';
      }
    } catch (_) {
      _shortAreaName = 'GPS Zone';
      _locationLabel =
          'GPS (${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)})';
    }

    // 3. Weather fetch via Open-Meteo with fallback baseline on errors
    bool loadedWeather = false;
    try {
      final weatherUri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=$lat&longitude=$lon'
        '&current=temperature_2m,apparent_temperature,relative_humidity_2m,uv_index,precipitation,weather_code,wind_speed_10m'
        '&hourly=temperature_2m,precipitation,precipitation_probability,wind_speed_10m,weather_code'
        '&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,precipitation_probability_max,wind_speed_10m_max'
        '&forecast_days=6&timezone=auto',
      );
      final weatherRes = await http.get(weatherUri);
      if (weatherRes.statusCode == 200) {
        final data = jsonDecode(weatherRes.body) as Map<String, dynamic>;
        final current = (data['current'] as Map<String, dynamic>?) ?? {};

        _temperatureC = ((current['temperature_2m'] ?? 29.0) as num).toDouble();
        _feelsLikeC =
            ((current['apparent_temperature'] ?? _temperatureC) as num)
                .toDouble();
        _humidityPct = ((current['relative_humidity_2m'] ?? 75) as num).round();
        _uvIndex = ((current['uv_index'] ?? 0.0) as num).toDouble();
        _precipitationMm = ((current['precipitation'] ?? 0.0) as num).toDouble();
        _windKmh = ((current['wind_speed_10m'] ?? 0.0) as num).toDouble();
        _currentWeatherCode = ((current['weather_code'] ?? 2) as num).toInt();

        final hourly = (data['hourly'] as Map<String, dynamic>?) ?? {};
        final times = ((hourly['time'] as List?) ?? const []).cast<String>();
        final temps = (hourly['temperature_2m'] as List?) ?? const [];
        final precips = (hourly['precipitation'] as List?) ?? const [];
        final probs =
            (hourly['precipitation_probability'] as List?) ?? const [];
        final winds = (hourly['wind_speed_10m'] as List?) ?? const [];
        final codes = (hourly['weather_code'] as List?) ?? const [];

        final now = DateTime.now();
        final todayMidnight = DateTime(now.year, now.month, now.day);

        int currentHourIdx = 0;
        double bestDiff = double.infinity;
        for (int i = 0; i < times.length; i++) {
          final dt = DateTime.tryParse(times[i]);
          if (dt != null) {
            final diff = dt
                .difference(DateTime(now.year, now.month, now.day, now.hour))
                .inMinutes
                .abs()
                .toDouble();
            if (diff < bestDiff) {
              bestDiff = diff;
              currentHourIdx = i;
            }
          }
        }

        int startIdx = currentHourIdx;
        int backSteps = 0;
        while (startIdx > 0 && backSteps < 6) {
          final prevDt = DateTime.tryParse(times[startIdx - 1]);
          if (prevDt == null || prevDt.isBefore(todayMidnight)) break;
          startIdx--;
          backSteps++;
        }
        final int endIdx = times.isEmpty
            ? -1
            : (currentHourIdx + 16).clamp(startIdx, times.length - 1);

        final List<_HourlyForecastItem> builtTimeline = [];
        int foundNowIdx = 0;

        for (int i = startIdx; i <= endIdx; i++) {
          final dt = DateTime.tryParse(times[i]) ??
              DateTime(now.year, now.month, now.day).add(Duration(hours: i));
          final isToday =
              dt.year == now.year && dt.month == now.month && dt.day == now.day;
          final tomorrow = now.add(const Duration(days: 1));
          final isTomorrow = dt.year == tomorrow.year &&
              dt.month == tomorrow.month &&
              dt.day == tomorrow.day;

          final isNowSlot = i == currentHourIdx;
          if (isNowSlot) {
            foundNowIdx = builtTimeline.length;
          }

          final slotProb = (i < probs.length && probs[i] != null)
              ? (probs[i] as num).round()
              : 0;
          final slotWind = (i < winds.length && winds[i] != null)
              ? (winds[i] as num).toDouble()
              : _windKmh;

          builtTimeline.add(
            _HourlyForecastItem(
              hour24: dt.hour,
              timeLabel: isNowSlot ? 'Now' : _formatHourLabel(dt.hour),
              dayTag: isNowSlot
                  ? 'Live'
                  : (isToday
                      ? 'Today'
                      : (isTomorrow ? 'Tmrw' : _formatWeekday(dt.weekday))),
              tempC: isNowSlot
                  ? _temperatureC.round()
                  : ((i < temps.length && temps[i] != null)
                      ? (temps[i] as num).round()
                      : _temperatureC.round()),
              precipMm: isNowSlot
                  ? _precipitationMm
                  : ((i < precips.length && precips[i] != null)
                      ? (precips[i] as num).toDouble()
                      : 0.0),
              precipProb: slotProb,
              windKmh: isNowSlot ? _windKmh : slotWind,
              weatherCode: isNowSlot
                  ? _currentWeatherCode
                  : ((i < codes.length && codes[i] != null)
                      ? (codes[i] as num).toInt()
                      : _currentWeatherCode),
              isCurrentHour: isNowSlot,
            ),
          );
        }

        _timelineHours = builtTimeline;
        _nowTimelineIndex = foundNowIdx;
        _selectedTimelineIndex = -1;

        final List<double> rainSlice = [];
        for (int i = currentHourIdx;
            i < currentHourIdx + 8 && i < precips.length;
            i++) {
          rainSlice.add(((precips[i] ?? 0.0) as num).toDouble());
        }
        if (rainSlice.isNotEmpty) {
          final maxVal = rainSlice.reduce((a, b) => a > b ? a : b);
          _hourlyRainBars = rainSlice
              .map((v) => maxVal > 0 ? (v / maxVal).clamp(0.14, 1.0) : 0.15)
              .toList();
        }

        final Map<String, List<int>> dailyWindBuckets = {};
        for (int i = 0; i < times.length; i++) {
          final dayKey = times[i].length >= 10 ? times[i].substring(0, 10) : '';
          if (dayKey.isEmpty) continue;
          final wVal = (i < winds.length && winds[i] != null)
              ? (winds[i] as num).round()
              : _windKmh.round();
          dailyWindBuckets.putIfAbsent(dayKey, () => []).add(wVal);
        }

        final daily = (data['daily'] as Map<String, dynamic>?) ?? {};
        final dDates = ((daily['time'] as List?) ?? const []).cast<String>();
        final dMax = (daily['temperature_2m_max'] as List?) ?? const [];
        final dMin = (daily['temperature_2m_min'] as List?) ?? const [];
        final dCodes = (daily['weather_code'] as List?) ?? const [];
        final dPrecipSum = (daily['precipitation_sum'] as List?) ?? const [];
        final dRainProb =
            (daily['precipitation_probability_max'] as List?) ?? const [];
        final dWindMax = (daily['wind_speed_10m_max'] as List?) ?? const [];

        if (dMax.isNotEmpty && dMin.isNotEmpty) {
          _todayHighC = ((dMax[0] ?? 33) as num).round();
          _todayLowC = ((dMin[0] ?? 24) as num).round();
        }
        if (dRainProb.length > 1 && dRainProb[1] != null) {
          _tomorrowRainChance = (dRainProb[1] as num).round();
        }

        final List<_DailyForecastItem> builtDays = [];
        for (int i = 0; i < dDates.length && i < 6; i++) {
          final dt = DateTime.tryParse(dDates[i]) ?? now.add(Duration(days: i));
          final dayKey = dDates[i];
          final windList = dailyWindBuckets[dayKey] ?? const [];
          final minW = windList.isNotEmpty
              ? windList.reduce((a, b) => a < b ? a : b)
              : 1;
          final maxW = (i < dWindMax.length && dWindMax[i] != null)
              ? (dWindMax[i] as num).round()
              : (windList.isNotEmpty
                  ? windList.reduce((a, b) => a > b ? a : b)
                  : 5);

          builtDays.add(
            _DailyForecastItem(
              dayLabel: i == 0 ? 'Today' : _formatWeekday(dt.weekday),
              isToday: i == 0,
              minTempC: ((i < dMin.length ? dMin[i] : 24) as num).round(),
              maxTempC: ((i < dMax.length ? dMax[i] : 33) as num).round(),
              totalPrecipMm: (i < dPrecipSum.length && dPrecipSum[i] != null)
                  ? (dPrecipSum[i] as num).toDouble()
                  : 0.0,
              rainChance: (i < dRainProb.length && dRainProb[i] != null)
                  ? (dRainProb[i] as num).round()
                  : 0,
              minWindKmh: minW,
              maxWindKmh: maxW < minW ? minW : maxW,
              weatherCode: ((i < dCodes.length ? dCodes[i] : 2) as num).toInt(),
            ),
          );
        }
        _dailyRows = builtDays;
        loadedWeather = true;
        _statusNote = locationNote;
      } else {
        _applyFallbackTelemetry('Weather API HTTP ${weatherRes.statusCode}');
      }
    } catch (e) {
      _applyFallbackTelemetry('Weather fetch failed ($e)');
    }

    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (loadedWeather && locationNote != null) {
        _statusNote = locationNote;
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _mapController.move(_currentLatLng, 14.5);
      _scrollToNowPill();
      _evaluateRiskAlerts();
    });
  }

  void _scrollToNowPill() {
    if (!_hourlyScrollController.hasClients) return;
    const itemWidthWithGap = 76.0;
    final targetOffset = (_nowTimelineIndex * itemWidthWithGap - 60.0)
        .clamp(0.0, _hourlyScrollController.position.maxScrollExtent);
    _hourlyScrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  _HourlyForecastItem? get _selectedSlot {
    if (_selectedTimelineIndex < 0 ||
        _selectedTimelineIndex >= _timelineHours.length) {
      return null;
    }
    return _timelineHours[_selectedTimelineIndex];
  }

  String _formatHourLabel(int hour24) {
    if (hour24 == 0) return '12 AM';
    if (hour24 == 12) return '12 PM';
    if (hour24 > 12) return '${hour24 - 12} PM';
    return '$hour24 AM';
  }

  String _formatWeekday(int weekday) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return names[(weekday - 1).clamp(0, 6)];
  }

  String _weatherDescription(int code) {
    if (code == 0) return 'Clear';
    if (code <= 3) return 'Cloudy';
    if (code <= 48) return 'Foggy';
    if (code <= 57) return 'Drizzle';
    if (code <= 67) return 'Rain';
    if (code <= 82) return 'Showers';
    if (code >= 95) return 'Thunderstorm';
    return 'Partly Cloudy';
  }

  IconData _weatherIcon(int code) {
    if (code == 0) return Icons.wb_sunny_rounded;
    if (code <= 3) return Icons.cloud_rounded;
    if (code <= 57) return Icons.grain_rounded;
    if (code <= 82) return Icons.water_drop_rounded;
    if (code >= 95) return Icons.thunderstorm_rounded;
    return Icons.cloud_queue_rounded;
  }

  Color _weatherIconColor(int code, bool isDark) {
    if (code == 0) return Colors.amber;
    if (code <= 3) return isDark ? Colors.white70 : Colors.blueGrey;
    return const Color(0xFF4FC3F7);
  }

  String _uvAdvisory(double uv) {
    if (uv >= 11) return 'Extreme sun exposure.';
    if (uv >= 8) return 'Very high UV protection needed.';
    if (uv >= 6) return 'High UV; use sun protection.';
    if (uv >= 3) return 'Moderate daytime UV.';
    return 'Low UV exposure.';
  }

  String get _modeTitle {
    switch (_metricMode) {
      case _ForecastMetricMode.temperature:
        return 'Conditions';
      case _ForecastMetricMode.precipitation:
        return 'Precipitation';
      case _ForecastMetricMode.wind:
        return 'Wind';
    }
  }

  String get _modeSubtitle {
    switch (_metricMode) {
      case _ForecastMetricMode.temperature:
        return 'Temperature (°C)';
      case _ForecastMetricMode.precipitation:
        return 'Intensity • Chance of Rain';
      case _ForecastMetricMode.wind:
        return 'Speed (km/h) • Gusts';
    }
  }

  bool get _hasActiveRain =>
      _precipitationMm > 0.0 ||
      (_currentWeatherCode >= 51 && _currentWeatherCode <= 82);

  double get _calculatedRisk {
    if (_demoScenario == _DemoScenario.flood) return 0.92;
    if (_demoScenario == _DemoScenario.normal) return 0.16;

    double score = 0.18;
    score += (_precipitationMm * 0.045).clamp(0.0, 0.50);
    score += (_windKmh * 0.005).clamp(0.0, 0.20);
    if (_currentWeatherCode >= 95) score += 0.18;
    if (_tomorrowRainChance >= 80) score += 0.08;
    return score.clamp(0.10, 0.98);
  }

  String get _riskLabel {
    final pct = _calculatedRisk * 100;
    if (pct >= 80) return 'RED ALERT';
    if (pct > 50) return 'LEVEL WARNING';
    if (pct >= 40 || _hasActiveRain) return 'MODERATE RISK';
    return 'LOW RISK';
  }

  Color _riskColor(bool isDark) {
    final pct = _calculatedRisk * 100;
    if (pct >= 80) {
      return isDark ? ClimaColors.darkAlert : ClimaColors.coralAlert;
    }
    if (pct > 50) {
      return const Color(0xFFD9822B);
    }
    if (pct >= 40 || _hasActiveRain) {
      return const Color(0xFFCA8A04);
    }
    return ClimaColors.safeGreen;
  }

  String get _advisoryBannerTitle {
    final pct = _calculatedRisk * 100;
    if (pct >= 80) {
      return 'RED ALERT • CRITICAL FLOOD / HEAVY RAIN WARNING';
    }
    if (pct > 50) {
      return 'LEVEL WARNING • ELEVATED RAINFALL RISK';
    }
    if (_hasActiveRain) {
      return 'WEATHER ADVISORY • ACTIVE RAINFALL';
    }
    return 'NORMAL CONDITIONS • NO ACTIVE DISASTER ALERT';
  }

  IconData get _immediateActionIcon {
    if (_calculatedRisk >= 0.50 || _precipitationMm >= 5.0) {
      return Icons.flood_rounded;
    }
    if (_hasActiveRain || _calculatedRisk >= 0.40) {
      return Icons.umbrella_rounded;
    }
    return Icons.info_rounded;
  }

  String get _immediateActionText {
    if (_calculatedRisk >= 0.80) {
      return 'RED ALERT: Avoid low-lying roads, monitor nearby river levels, and move to safe elevated ground.';
    }
    if (_calculatedRisk > 0.50) {
      return 'LEVEL WARNING: Prepare your emergency kit, check drainage routes, and watch for heavier rainfall.';
    }
    if (_hasActiveRain) {
      return 'Rain or wet conditions detected nearby. Use caution on slippery roads and keep your phone charged.';
    }
    return 'Weather conditions around your current GPS location are stable. Review your 72-hour readiness checklist periodically.';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mutedColor = isDark ? ClimaColors.darkMuted : ClimaColors.lightMuted;
    final activeRiskColor = _riskColor(isDark);

    final activeSlot = _selectedSlot;
    final displayTempC =
        activeSlot != null ? activeSlot.tempC : _temperatureC.round();
    final displayCode =
        activeSlot != null ? activeSlot.weatherCode : _currentWeatherCode;
    final displayRainMm =
        activeSlot != null ? activeSlot.precipMm : _precipitationMm;
    final displayWindKmh =
        activeSlot != null ? activeSlot.windKmh : _windKmh;

    int weekMin = 20;
    int weekMax = 35;
    if (_dailyRows.isNotEmpty) {
      weekMin =
          _dailyRows.map((d) => d.minTempC).reduce((a, b) => a < b ? a : b);
      weekMax =
          _dailyRows.map((d) => d.maxTempC).reduce((a, b) => a > b ? a : b);
      if (weekMax <= weekMin) weekMax = weekMin + 5;
    }

    int weekWindMin = 0;
    int weekWindMax = 15;
    if (_dailyRows.isNotEmpty) {
      weekWindMin =
          _dailyRows.map((d) => d.minWindKmh).reduce((a, b) => a < b ? a : b);
      weekWindMax =
          _dailyRows.map((d) => d.maxWindKmh).reduce((a, b) => a > b ? a : b);
      if (weekWindMax <= weekWindMin) weekWindMax = weekWindMin + 5;
    }

    return RefreshIndicator(
      onRefresh: _loadLiveLocationAndWeather,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Header: GPS icon, location label, Refresh button, LIVE GPS / DEMO badge
          Row(
            children: [
              const Icon(Icons.my_location_rounded,
                  size: 18, color: ClimaColors.tealPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _locationLabel,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: 'Refresh Live GPS & Weather',
                icon: _isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 20),
                onPressed: _isLoading ? null : _loadLiveLocationAndWeather,
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: ClimaColors.safeGreen.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _demoScenario == _DemoScenario.live ? 'LIVE GPS' : 'DEMO',
                  style: const TextStyle(
                    color: ClimaColors.safeGreen,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Demo scenario chips: Live GPS, Normal, Flood / Rain
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _DemoChip(
                  label: 'Live GPS',
                  selected: _demoScenario == _DemoScenario.live,
                  onTap: () => _applyDemoScenario(_DemoScenario.live),
                ),
                const SizedBox(width: 6),
                _DemoChip(
                  label: 'Normal',
                  selected: _demoScenario == _DemoScenario.normal,
                  onTap: () => _applyDemoScenario(_DemoScenario.normal),
                ),
                const SizedBox(width: 6),
                _DemoChip(
                  label: 'Flood / Rain',
                  selected: _demoScenario == _DemoScenario.flood,
                  onTap: () => _applyDemoScenario(_DemoScenario.flood),
                ),
              ],
            ),
          ),
          if (_statusNote != null) ...[
            const SizedBox(height: 6),
            Text(
              _statusNote!,
              style: TextStyle(fontSize: 11, color: mutedColor),
            ),
          ],
          const SizedBox(height: 12),
          // Alert banner with STOP SIREN (while active) and close (X) button
          if (_showAlertBanner) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: activeRiskColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    _calculatedRisk > 0.50
                        ? Icons.warning_rounded
                        : Icons.check_circle_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _riskLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                          ),
                        ),
                        Text(
                          _advisoryBannerTitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_sirenPlaying)
                    TextButton(
                      onPressed: _stopSiren,
                      child: const Text(
                        'STOP SIREN',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon:
                        const Icon(Icons.close, color: Colors.white, size: 18),
                    onPressed: () => setState(() => _showAlertBanner = false),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          // Circular Risk Gauge
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Column(
                children: [
                  SizedBox(
                    width: 160,
                    height: 160,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 150,
                          height: 150,
                          child: CircularProgressIndicator(
                            value: _calculatedRisk,
                            strokeWidth: 12,
                            backgroundColor:
                                activeRiskColor.withValues(alpha: 0.16),
                            valueColor:
                                AlwaysStoppedAnimation<Color>(activeRiskColor),
                            strokeCap: StrokeCap.round,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'CURRENT RISK LEVEL:',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: mutedColor,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${(_calculatedRisk * 100).round()}%',
                              style: TextStyle(
                                fontSize: 34,
                                fontWeight: FontWeight.w800,
                                color: activeRiskColor,
                                height: 1.1,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _riskLabel,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: activeRiskColor,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          // Live OpenStreetMap card with recenter FAB
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Live Location Map',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              Text(
                '${_currentLatLng.latitude.toStringAsFixed(4)}, ${_currentLatLng.longitude.toStringAsFixed(4)}',
                style: TextStyle(fontSize: 11, color: mutedColor),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              height: 195,
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _currentLatLng,
                      initialZoom: 14.5,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.climaguard.app',
                      ),
                      CircleLayer(
                        circles: [
                          CircleMarker(
                            point: _currentLatLng,
                            radius: 55,
                            useRadiusInMeter: true,
                            color: activeRiskColor.withValues(alpha: 0.18),
                            borderColor: activeRiskColor,
                            borderStrokeWidth: 2,
                          ),
                        ],
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _currentLatLng,
                            width: 44,
                            height: 44,
                            child: Container(
                              decoration: BoxDecoration(
                                color: ClimaColors.tealPrimary,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 3),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black26,
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.person_pin_circle_rounded,
                                color: Colors.white,
                                size: 24,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: FloatingActionButton.small(
                      heroTag: 'recenter_gps_btn',
                      backgroundColor: ClimaColors.tealPrimary,
                      foregroundColor: Colors.white,
                      onPressed: () =>
                          _mapController.move(_currentLatLng, 15.0),
                      child: const Icon(Icons.my_location_rounded, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Forecast header + "Back to Now" pill when inspecting a specific hour
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Local Weather Forecast',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              if (activeSlot != null)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    setState(() => _selectedTimelineIndex = -1);
                    _scrollToNowPill();
                  },
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: ClimaColors.tealPrimary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.bolt_rounded,
                            size: 14, color: ClimaColors.tealPrimary),
                        SizedBox(width: 4),
                        Text(
                          'Back to Now',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: ClimaColors.tealPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          // Hero weather card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'MY LOCATION',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.0,
                          color: mutedColor,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.near_me_rounded, size: 11, color: mutedColor),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _shortAreaName,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '$displayTempC°',
                    style: const TextStyle(
                      fontSize: 52,
                      fontWeight: FontWeight.w300,
                      height: 1.05,
                    ),
                  ),
                  Text(
                    _weatherDescription(displayCode),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: mutedColor,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'H:$_todayHighC°  L:$_todayLowC°',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: mutedColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Interactive forecast card (mode pills + hourly strip + 6-day rows)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _modeTitle,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              _modeSubtitle,
                              style: TextStyle(fontSize: 11, color: mutedColor),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.06)
                                : ClimaColors.lightBg,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _ModePillButton(
                                icon: Icons.thermostat_rounded,
                                tooltip: 'Temperature',
                                selected: _metricMode ==
                                    _ForecastMetricMode.temperature,
                                onTap: () => setState(() => _metricMode =
                                    _ForecastMetricMode.temperature),
                              ),
                              _ModePillButton(
                                icon: Icons.water_drop_rounded,
                                tooltip: 'Precipitation',
                                selected: _metricMode ==
                                    _ForecastMetricMode.precipitation,
                                onTap: () => setState(() => _metricMode =
                                    _ForecastMetricMode.precipitation),
                              ),
                              _ModePillButton(
                                icon: Icons.air_rounded,
                                tooltip: 'Wind',
                                selected:
                                    _metricMode == _ForecastMetricMode.wind,
                                onTap: () => setState(() =>
                                    _metricMode = _ForecastMetricMode.wind),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_expandTodayHourly && _timelineHours.isNotEmpty) ...[
                    SizedBox(
                      height: 108,
                      width: double.infinity,
                      child: ListView.separated(
                        controller: _hourlyScrollController,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: _timelineHours.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (context, index) {
                          final slot = _timelineHours[index];
                          final isSelected = _selectedTimelineIndex == -1
                              ? slot.isCurrentHour
                              : _selectedTimelineIndex == index;

                          String bottomMetricText;
                          double rainFillFactor = 0.0;
                          if (_metricMode == _ForecastMetricMode.temperature) {
                            bottomMetricText = '${slot.tempC}°';
                          } else if (_metricMode ==
                              _ForecastMetricMode.precipitation) {
                            bottomMetricText = '${slot.precipProb}%';
                            rainFillFactor =
                                (slot.precipMm / 3.0).clamp(0.18, 1.0);
                          } else {
                            bottomMetricText = '${slot.windKmh.round()} km/h';
                          }

                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              setState(() {
                                _selectedTimelineIndex =
                                    slot.isCurrentHour ? -1 : index;
                              });
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: 68,
                              padding: const EdgeInsets.symmetric(
                                  vertical: 7, horizontal: 6),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? ClimaColors.tealPrimary
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.04)
                                        : ClimaColors.lightBg),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? ClimaColors.tealPrimary
                                      : (isDark
                                          ? ClimaColors.darkBorder
                                          : ClimaColors.lightBorder),
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    slot.dayTag,
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      color: isSelected
                                          ? Colors.white70
                                          : ClimaColors.tealPrimary,
                                    ),
                                  ),
                                  Text(
                                    slot.timeLabel,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: isSelected
                                          ? Colors.white
                                          : mutedColor,
                                    ),
                                  ),
                                  if (_metricMode ==
                                      _ForecastMetricMode.precipitation)
                                    Container(
                                      width: 24,
                                      height: 24,
                                      alignment: Alignment.bottomCenter,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF38BDF8)
                                            .withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: FractionallySizedBox(
                                        heightFactor: rainFillFactor,
                                        widthFactor: 1,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? Colors.white
                                                : const Color(0xFF0284C7),
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    Icon(
                                      _metricMode == _ForecastMetricMode.wind
                                          ? Icons.air_rounded
                                          : _weatherIcon(slot.weatherCode),
                                      size: 19,
                                      color: isSelected
                                          ? Colors.white
                                          : (_metricMode ==
                                                  _ForecastMetricMode.wind
                                              ? ClimaColors.tealPrimary
                                              : _weatherIconColor(
                                                  slot.weatherCode, isDark)),
                                    ),
                                  Text(
                                    bottomMetricText,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: isSelected ? Colors.white : null,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const Padding(
                      padding:
                          EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                      child: Divider(height: 1),
                    ),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      children: _dailyRows.map((day) {
                        final tempRange = (weekMax - weekMin).toDouble();
                        final startFraction = ((day.minTempC - weekMin) /
                                tempRange)
                            .clamp(0.0, 0.7);
                        final widthFraction =
                            ((day.maxTempC - day.minTempC) / tempRange)
                                .clamp(0.2, 1.0);

                        final windRange = (weekWindMax - weekWindMin).toDouble();
                        final windWidth =
                            ((day.maxWindKmh - day.minWindKmh) / windRange)
                                .clamp(0.25, 1.0);

                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: day.isToday
                              ? () => setState(() =>
                                  _expandTodayHourly = !_expandTodayHourly)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 7),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 52,
                                  child: Text(
                                    day.dayLabel,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: day.isToday
                                          ? FontWeight.w800
                                          : FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Icon(
                                  _weatherIcon(day.weatherCode),
                                  size: 19,
                                  color:
                                      _weatherIconColor(day.weatherCode, isDark),
                                ),
                                const SizedBox(width: 8),
                                if (_metricMode ==
                                    _ForecastMetricMode.temperature) ...[
                                  SizedBox(
                                    width: 30,
                                    child: Text(
                                      '${day.minTempC}°',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: mutedColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        final totalW = constraints.maxWidth;
                                        return Container(
                                          height: 5,
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? Colors.white12
                                                : Colors.black12,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Stack(
                                            children: [
                                              Positioned(
                                                left: totalW * startFraction,
                                                width: (totalW * widthFraction)
                                                    .clamp(16.0, totalW),
                                                top: 0,
                                                bottom: 0,
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    gradient:
                                                        const LinearGradient(
                                                      colors: [
                                                        Color(0xFFF59E0B),
                                                        Color(0xFFEA580C),
                                                      ],
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(4),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 30,
                                    child: Text(
                                      '${day.maxTempC}°',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ] else if (_metricMode ==
                                    _ForecastMetricMode.precipitation) ...[
                                  Expanded(
                                    child: Row(
                                      children: List.generate(7, (i) {
                                        final activeBars =
                                            ((day.rainChance / 100.0) * 7)
                                                .ceil()
                                                .clamp(1, 7);
                                        final isLit = i < activeBars;
                                        return Expanded(
                                          child: Container(
                                            margin: const EdgeInsets.symmetric(
                                                horizontal: 1.5),
                                            height: 10 + (i * 1.2),
                                            decoration: BoxDecoration(
                                              color: isLit
                                                  ? const Color(0xFF38BDF8)
                                                  : (isDark
                                                      ? Colors.white12
                                                      : Colors.black12),
                                              borderRadius:
                                                  BorderRadius.circular(2),
                                            ),
                                          ),
                                        );
                                      }),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 46,
                                    child: Text(
                                      '${day.totalPrecipMm.toStringAsFixed(0)} mm',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: mutedColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  SizedBox(
                                    width: 34,
                                    child: Text(
                                      '${day.rainChance}%',
                                      textAlign: TextAlign.right,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF38BDF8),
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  Expanded(
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        final totalW = constraints.maxWidth;
                                        return Container(
                                          height: 5,
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? Colors.white12
                                                : Colors.black12,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Align(
                                            alignment: Alignment.centerLeft,
                                            child: Container(
                                              width: (totalW * windWidth)
                                                  .clamp(18.0, totalW),
                                              decoration: BoxDecoration(
                                                color: ClimaColors.tealPrimary,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${day.minWindKmh}–${day.maxWindKmh} km/h',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // 2x2 metric tiles: Feels Like, Humidity, UV Index, Wind Speed
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: tileWidth,
                    child: _DetailMetricCard(
                      label: 'FEELS LIKE',
                      icon: Icons.device_thermostat_rounded,
                      value: '${_feelsLikeC.round()}°',
                      subtitle: 'Apparent temperature at your location.',
                      mutedColor: mutedColor,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _DetailMetricCard(
                      label: 'HUMIDITY',
                      icon: Icons.water_rounded,
                      value: '$_humidityPct%',
                      subtitle: 'Live atmospheric moisture level.',
                      mutedColor: mutedColor,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _DetailMetricCard(
                      label: 'UV INDEX',
                      icon: Icons.wb_sunny_rounded,
                      value: _uvIndex.toStringAsFixed(1),
                      subtitle: _uvAdvisory(_uvIndex),
                      mutedColor: mutedColor,
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _DetailMetricCard(
                      label: 'WIND SPEED',
                      icon: Icons.air_rounded,
                      value: '${displayWindKmh.toStringAsFixed(1)} km/h',
                      subtitle: 'Current surface airflow speed.',
                      mutedColor: mutedColor,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          // Live meteorological telemetry cards
          Text(
            'Live Meteorological Telemetry',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Rainfall (Current):',
                            style: TextStyle(fontSize: 12, color: mutedColor)),
                        const SizedBox(height: 2),
                        Text(
                          '${displayRainMm.toStringAsFixed(1)} mm',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          height: 46,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: _hourlyRainBars.map((level) {
                              final isPeak = level > 0.65;
                              return Container(
                                width: 10,
                                height: 46 * level,
                                decoration: BoxDecoration(
                                  color: isPeak
                                      ? ClimaColors.tealPrimary
                                      : ClimaColors.tealPrimary
                                          .withValues(alpha: 0.35),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 4,
                child: Column(
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 11),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Temp:',
                                    style: TextStyle(
                                        fontSize: 12, color: mutedColor)),
                                Text(
                                  '${_temperatureC.toStringAsFixed(1)}°C',
                                  style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                            const Icon(Icons.thermostat_rounded,
                                color: ClimaColors.tealPrimary),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 11),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Wind:',
                                    style: TextStyle(
                                        fontSize: 12, color: mutedColor)),
                                Text(
                                  '${_windKmh.toStringAsFixed(1)} km/h',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: activeRiskColor,
                                  ),
                                ),
                              ],
                            ),
                            Icon(Icons.air_rounded, color: activeRiskColor),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Immediate actions guidance card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_immediateActionIcon, color: activeRiskColor, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Immediate Actions:',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _immediateActionText,
                          style: TextStyle(
                              fontSize: 12, color: mutedColor, height: 1.35),
                        ),
                      ],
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
}

class _DemoChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DemoChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? ClimaColors.tealPrimary
              : ClimaColors.tealPrimary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : ClimaColors.tealPrimary,
          ),
        ),
      ),
    );
  }
}

class _ModePillButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _ModePillButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? ClimaColors.tealPrimary : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(
            icon,
            size: 16,
            color: selected ? Colors.white : ClimaColors.lightMuted,
          ),
        ),
      ),
    );
  }
}

class _DetailMetricCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final String value;
  final String subtitle;
  final Color mutedColor;

  const _DetailMetricCard({
    required this.label,
    required this.icon,
    required this.value,
    required this.subtitle,
    required this.mutedColor,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: mutedColor),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: mutedColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: mutedColor),
            ),
          ],
        ),
      ),
    );
  }
}

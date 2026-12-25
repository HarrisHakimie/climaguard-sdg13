import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'data_signal.dart';
import 'database_helper.dart';

enum SyncState { notSet, connecting, connected, offline }

class SyncStatus {
  final SyncState state;
  final String message;

  const SyncStatus(this.state, this.message);
}

// Keeps the SQLite database of this device the same as the shared MySQL
// database (XAMPP). Every few seconds it sends the changes made on this
// device and takes over the changes made on other devices. Without a
// connection the app keeps working with SQLite, and the changes are sent
// when the server is reachable again.
class SyncService {
  SyncService._();
  static final SyncService instance = SyncService._();

  // Same value as API_KEY in climaguard_api/sync.php
  static const String apiKey = 'climaguard-demo';
  static const String apiPath = '/climaguard_api/sync.php';
  static const Duration _interval = Duration(seconds: 3);
  static const Duration _timeout = Duration(seconds: 8);

  final ValueNotifier<SyncStatus> status = ValueNotifier(
    const SyncStatus(SyncState.connecting, 'Connecting...'),
  );

  // Address of the API, empty when it is not set yet
  String serverUrl = '';

  Timer? _timer;
  bool _busy = false;
  bool _again = false;
  // Fingerprint of the shared data this device already has
  String _hash = '';

  Future<void> start() async {
    if (_timer != null) return;
    _timer = Timer.periodic(_interval, (_) => syncNow());
    DatabaseHelper.onLocalChange = syncNow;
    try {
      final db = await DatabaseHelper.instance.database;
      final rows = await db.query(
        'sync_state',
        where: 'name = ?',
        whereArgs: ['server_url'],
      );
      if (rows.isNotEmpty) {
        serverUrl = rows.first['value'] as String;
      } else if (kIsWeb) {
        // The web version normally runs on the same laptop as XAMPP.
        serverUrl = 'http://${Uri.base.host}$apiPath';
      } else {
        // IP address of the laptop that runs XAMPP
        serverUrl = normalizeAddress('10.63.149.252');
      }
    } catch (e) {
      status.value = SyncStatus(SyncState.offline, 'Local database error: $e');
      return;
    }
    await syncNow();
  }

  // Accepts "192.168.0.5", "192.168.0.5:8081" or a full address.
  static String normalizeAddress(String input) {
    var text = input.trim();
    if (text.isEmpty) return '';
    if (!text.contains('://')) text = 'http://$text';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) return '';
    if (uri.path.isEmpty || uri.path == '/') {
      return uri.replace(path: apiPath).toString();
    }
    return uri.toString();
  }

  Future<void> setServer(String input) async {
    serverUrl = normalizeAddress(input);
    _hash = '';
    status.value = const SyncStatus(SyncState.connecting, 'Connecting...');
    final db = await DatabaseHelper.instance.database;
    await db.insert(
      'sync_state',
      {'name': 'server_url', 'value': serverUrl},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await syncNow();
  }

  Future<void> syncNow() async {
    // A change that arrives during a sync is sent straight after it.
    if (_busy) {
      _again = true;
      return;
    }
    if (serverUrl.isEmpty) {
      status.value = const SyncStatus(
        SyncState.notSet,
        'Enter the IP address of the laptop that runs XAMPP.',
      );
      return;
    }
    _busy = true;
    final url = serverUrl;
    try {
      await _sync(url);
      if (url == serverUrl) {
        status.value = const SyncStatus(
          SyncState.connected,
          'Connected. This device has the same data as the server.',
        );
      }
    } on TimeoutException {
      _setOffline(url, 'The server did not answer. Check the IP address, the '
          'Wi-Fi and Windows Firewall.');
    } on http.ClientException {
      _setOffline(url, 'Cannot reach the server. Check that Apache is running '
          'and that this device uses the same Wi-Fi as the laptop.');
    } catch (e) {
      _setOffline(url, '$e');
    } finally {
      _busy = false;
      if (_again) {
        _again = false;
        unawaited(syncNow());
      }
    }
  }

  void _setOffline(String url, String message) {
    if (url == serverUrl) {
      status.value = SyncStatus(SyncState.offline, message);
    }
  }

  Future<void> _sync(String url) async {
    final helper = DatabaseHelper.instance;
    var changes = await helper.readSyncChanges();
    var answer = await _post(url, {...changes.toJson(), 'hash': _hash});
    if (answer['seeded'] != true) {
      // The shared database is still empty: this device fills it.
      changes = await helper.readSyncChanges(everything: true);
      answer = await _post(url, {...changes.toJson(), 'seed': true});
    }
    if (url != serverUrl) return;

    if (answer['applied'] == true) await helper.markSyncSent(changes);
    if (answer['shelters'] is List && answer['logs'] is List) {
      final changed = await helper.applySharedData(
        _rows(answer['shelters']),
        _rows(answer['logs']),
      );
      if (changed) notifyDataChanged();
    }
    _hash = answer['hash'] as String;
  }

  List<Map<String, Object?>> _rows(Object? list) => [
        for (final row in list as List) Map<String, Object?>.from(row as Map),
      ];

  Future<Map<String, dynamic>> _post(
    String url,
    Map<String, Object?> body,
  ) async {
    final response = await http
        .post(
          Uri.parse(url),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({...body, 'key': apiKey}),
        )
        .timeout(_timeout);
    Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      data = null;
    }
    if (data is! Map<String, dynamic>) {
      throw 'The address does not answer like the ClimaGuard API '
          '(HTTP ${response.statusCode}). Check the climaguard_api folder.';
    }
    if (data['ok'] != true) throw 'Server error: ${data['error']}';
    return data;
  }
}
// END OF FILE

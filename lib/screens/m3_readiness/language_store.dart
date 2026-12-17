import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

// Saves the language choice with SQLite
class LanguageStore {
  LanguageStore._(this._db, this._values);

  final Database _db;
  final Map<String, bool> _values;

  static Future<LanguageStore> getInstance() async {
    final db = await openDatabase(
      join(await getDatabasesPath(), 'm3_settings.db'),
      version: 1,
      onCreate: (newDb, version) => newDb.execute(
          'CREATE TABLE settings (name TEXT PRIMARY KEY, value INTEGER)'),
    );
    final rows = await db.query('settings');
    return LanguageStore._(db, {
      for (final row in rows) row['name'] as String: row['value'] == 1,
    });
  }

  bool? getBool(String name) => _values[name];

  Future<void> setBool(String name, bool value) async {
    _values[name] = value;
    await _db.insert(
      'settings',
      {'name': name, 'value': value ? 1 : 0},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}

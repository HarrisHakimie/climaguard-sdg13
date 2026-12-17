import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/readiness_log_model.dart';
import '../models/shelter_model.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('climaguard.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 1,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createDB,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    // 1. Jadual Pusat Pemindahan (Shelters)
    await db.execute('''
      CREATE TABLE shelters (
        shelter_id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        district TEXT NOT NULL,
        capacity INTEGER NOT NULL,
        occupied INTEGER NOT NULL,
        contact_phone TEXT NOT NULL,
        status TEXT NOT NULL
      )
    ''');

    // 2. Jadual Rekod Kesiapsiagaan Pengguna (Readiness Logs - FK ke shelters)
    await db.execute('''
      CREATE TABLE readiness_logs (
        log_id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_name TEXT NOT NULL,
        household_size INTEGER NOT NULL,
        water_checked INTEGER NOT NULL,
        food_checked INTEGER NOT NULL,
        first_aid_checked INTEGER NOT NULL,
        powerbank_checked INTEGER NOT NULL,
        docs_checked INTEGER NOT NULL,
        readiness_score REAL NOT NULL,
        risk_tier TEXT NOT NULL,
        shelter_id INTEGER NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (shelter_id) REFERENCES shelters (shelter_id) ON DELETE CASCADE
      )
    ''');

    // 3. Jadual Amaran Cuaca (Alerts)
    await db.execute('''
      CREATE TABLE alerts (
        alert_id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        severity TEXT NOT NULL,
        region TEXT NOT NULL,
        rainfall_mm REAL NOT NULL,
        water_level_m REAL NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    // 4. Jadual Pengguna Admin (Admin Users)
    await db.execute('''
      CREATE TABLE admin_users (
        admin_id INTEGER PRIMARY KEY AUTOINCREMENT,
        username TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        role TEXT NOT NULL
      )
    ''');

    await _seedInitialData(db);
  }

  Future<void> _seedInitialData(Database db) async {
    await db.insert('shelters', {
      'name': 'Dewan Sivik MBPJ',
      'district': 'Petaling Jaya',
      'capacity': 300,
      'occupied': 145,
      'contact_phone': '03-79563544',
      'status': 'Open',
    });
    await db.insert('shelters', {
      'name': 'PPS Dewan Raja Muda Musa',
      'district': 'Shah Alam (Seksyen 7)',
      'capacity': 450,
      'occupied': 390,
      'contact_phone': '03-55105811',
      'status': 'Open',
    });
    await db.insert('shelters', {
      'name': 'Dewan Serbaguna Kampung Baru',
      'district': 'Kuala Lumpur',
      'capacity': 250,
      'occupied': 250,
      'contact_phone': '03-26983300',
      'status': 'Full',
    });

    await db.insert('alerts', {
      'title': 'Amaran Banjir Kilat Tahap Jingga',
      'severity': 'High',
      'region': 'Lembah Klang & Shah Alam',
      'rainfall_mm': 68.5,
      'water_level_m': 3.42,
      'created_at': '2026-12-16 05:30',
    });

    await db.insert('admin_users', {
      'username': 'admin',
      'password_hash': 'admin123',
      'role': 'Emergency Coordinator',
    });

    await db.insert('readiness_logs', {
      'user_name': 'Aiman Hakim',
      'household_size': 4,
      'water_checked': 1,
      'food_checked': 1,
      'first_aid_checked': 1,
      'powerbank_checked': 1,
      'docs_checked': 0,
      'readiness_score': 80.0,
      'risk_tier': 'Ready',
      'shelter_id': 2,
      'updated_at': '2026-12-16 05:00',
    });
  }

  // ==================== CRUD: SHELTERS ====================
  Future<List<Shelter>> getAllShelters() async {
    final db = await instance.database;
    final result = await db.query('shelters', orderBy: 'shelter_id ASC');
    return result.map((map) => Shelter.fromMap(map)).toList();
  }

  // ==================== CRUD: READINESS LOGS ====================
  Future<int> insertReadinessLog(ReadinessLog log) async {
    final db = await instance.database;
    return await db.insert('readiness_logs', log.toMap());
  }

  Future<List<ReadinessLog>> getAllReadinessLogs() async {
    final db = await instance.database;
    final result = await db.rawQuery('''
      SELECT r.*, s.name AS shelter_name
      FROM readiness_logs r
      INNER JOIN shelters s ON r.shelter_id = s.shelter_id
      ORDER BY r.log_id DESC
    ''');
    return result.map((map) => ReadinessLog.fromMap(map)).toList();
  }

  Future<int> updateReadinessLog(ReadinessLog log) async {
    final db = await instance.database;
    return await db.update(
      'readiness_logs',
      log.toMap(),
      where: 'log_id = ?',
      whereArgs: [log.logId],
    );
  }

  Future<int> deleteReadinessLog(int logId) async {
    final db = await instance.database;
    return await db.delete(
      'readiness_logs',
      where: 'log_id = ?',
      whereArgs: [logId],
    );
  }

  // ==================== CRUD: ALERTS ====================
  Future<List<dynamic>> getAllAlerts() async {
    final db = await instance.database;
    return await db.query('alerts', orderBy: 'alert_id DESC');
  }

  // ==================== AUTH: ADMIN ====================
  Future<bool> verifyAdminLogin(String username, String password) async {
    final db = await instance.database;
    final res = await db.query(
      'admin_users',
      where: 'username = ? AND password_hash = ?',
      whereArgs: [username, password],
    );
    return res.isNotEmpty;
  }
}
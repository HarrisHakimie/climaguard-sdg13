import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/readiness_log_model.dart';
import '../models/shelter_model.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  // Version 2: shelter CRUD, shelter data aligned with M4 (4 shelters),
  // and GPS coordinates (latitude, longitude) for each shelter.
  // Raise this number whenever the schema or sample data changes, and add a
  // step to _upgradeDB so existing phones keep their data.
  static const int _dbVersion = 2;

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
      version: _dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    // 1. Evacuation centres (shelters)
    await db.execute('''
      CREATE TABLE shelters (
        shelter_id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        district TEXT NOT NULL,
        capacity INTEGER NOT NULL,
        occupied INTEGER NOT NULL,
        contact_phone TEXT NOT NULL,
        status TEXT NOT NULL,
        latitude REAL,
        longitude REAL
      )
    ''');

    // 2. User readiness records (readiness_logs, FK to shelters)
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

    // 3. Weather alerts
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

    // 4. Admin users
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

  // Moves existing phones from an older database version to the newest one
  // without deleting any user records.
  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // New columns for GPS coordinates (empty on old rows until updated below).
      await db.execute('ALTER TABLE shelters ADD COLUMN latitude REAL');
      await db.execute('ALTER TABLE shelters ADD COLUMN longitude REAL');

      // The first three sample shelters become the new sample shelters.
      // A row is only changed if it still has its original sample name,
      // so nothing an admin edited is overwritten.
      const oldNames = [
        'Dewan Sivik MBPJ',
        'PPS Dewan Raja Muda Musa',
        'Dewan Serbaguna Kampung Baru',
      ];
      for (var i = 0; i < oldNames.length; i++) {
        await db.update(
          'shelters',
          _shelterRow(_sampleShelters[i]),
          where: 'shelter_id = ? AND name = ?',
          whereArgs: [i + 1, oldNames[i]],
        );
      }

      // Add any sample shelter that is not in the table yet (the 4th one).
      for (final shelter in _sampleShelters) {
        final row = _shelterRow(shelter);
        await db.rawInsert('''
          INSERT INTO shelters
            (name, district, capacity, occupied, contact_phone, status,
             latitude, longitude)
          SELECT ?, ?, ?, ?, ?, ?, ?, ?
          WHERE NOT EXISTS (SELECT 1 FROM shelters WHERE name = ?)
        ''', [
          row['name'],
          row['district'],
          row['capacity'],
          row['occupied'],
          row['contact_phone'],
          row['status'],
          row['latitude'],
          row['longitude'],
          row['name'],
        ]);
      }
    }
  }

  // Sample evacuation centres (same centres as the M4 screen).
  // Occupancy numbers are only sample values for testing and screenshots.
  static const List<Map<String, Object>> _sampleShelters = [
    {
      'name': 'Dewan Komuniti Ampang Jaya',
      'district': 'Ampang Jaya, Selangor',
      'capacity': 350,
      'occupied': 120,
      'contact_phone': '03-4296 8100',
      'latitude': 3.1478,
      'longitude': 101.7618,
    },
    {
      'name': 'SK Taman Kosas Relief Hall',
      'district': 'Ampang, Selangor',
      'capacity': 220,
      'occupied': 190,
      'contact_phone': '03-4256 3120',
      'latitude': 3.1364,
      'longitude': 101.7732,
    },
    {
      'name': 'Kompleks Sukan Pandan Indah',
      'district': 'Pandan Indah, Selangor',
      'capacity': 400,
      'occupied': 0,
      'contact_phone': '03-9200 4410',
      'latitude': 3.1287,
      'longitude': 101.7586,
    },
    {
      'name': 'Pusat Pemindahan Keramat AU2',
      'district': 'Setiawangsa, KL',
      'capacity': 280,
      'occupied': 280,
      'contact_phone': '03-4251 9088',
      'latitude': 3.1731,
      'longitude': 101.7412,
    },
  ];

  // Status rule (same as the M4 screen):
  // Full when no space left, Limited from 85% occupied, otherwise Open.
  static String shelterStatusFor(int capacity, int occupied) {
    if (capacity <= 0 || occupied >= capacity) return 'Full';
    if (occupied / capacity >= 0.85) return 'Limited';
    return 'Open';
  }

  static Map<String, Object> _shelterRow(Map<String, Object> shelter) {
    return {
      ...shelter,
      'status': shelterStatusFor(
        shelter['capacity'] as int,
        shelter['occupied'] as int,
      ),
    };
  }

  Future<void> _seedInitialData(Database db) async {
    for (final shelter in _sampleShelters) {
      await db.insert('shelters', _shelterRow(shelter));
    }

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

  // READ all shelters
  Future<List<Shelter>> getAllShelters() async {
    final db = await instance.database;
    final result = await db.query('shelters', orderBy: 'shelter_id ASC');
    return result.map((map) => Shelter.fromMap(map)).toList();
  }

  // READ one shelter (null if it does not exist)
  Future<Shelter?> getShelterById(int shelterId) async {
    final db = await instance.database;
    final result = await db.query(
      'shelters',
      where: 'shelter_id = ?',
      whereArgs: [shelterId],
      limit: 1,
    );
    if (result.isEmpty) return null;
    return Shelter.fromMap(result.first);
  }

  // CREATE a shelter. Returns the new shelter_id.
  // The status is worked out from capacity and occupied.
  // Throws ArgumentError (use e.message) when the values are not valid.
  Future<int> insertShelter(Shelter shelter) async {
    _validateShelter(shelter);
    final db = await instance.database;
    final map = shelter.toMap();
    map.remove('shelter_id');
    map['status'] = shelterStatusFor(shelter.capacity, shelter.occupied);
    return await db.insert('shelters', map);
  }

  // UPDATE a shelter. Returns how many rows changed (1 = success).
  // Throws ArgumentError (use e.message) when the values are not valid.
  Future<int> updateShelter(Shelter shelter) async {
    if (shelter.shelterId == null) {
      throw ArgumentError('Shelter ID is missing.');
    }
    _validateShelter(shelter);
    final db = await instance.database;
    final map = shelter.toMap();
    map['status'] = shelterStatusFor(shelter.capacity, shelter.occupied);
    return await db.update(
      'shelters',
      map,
      where: 'shelter_id = ?',
      whereArgs: [shelter.shelterId],
    );
  }

  // How many readiness records use this shelter
  Future<int> countLogsForShelter(int shelterId) async {
    final db = await instance.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS total FROM readiness_logs WHERE shelter_id = ?',
      [shelterId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // DELETE a shelter.
  // Returns false (and deletes nothing) when readiness records still use
  // this shelter. Ask the admin to confirm, then call again with
  // deleteLogsToo: true to delete the shelter AND those records.
  Future<bool> deleteShelter(int shelterId,
      {bool deleteLogsToo = false}) async {
    final db = await instance.database;
    final logCount = await countLogsForShelter(shelterId);
    if (logCount > 0 && !deleteLogsToo) return false;

    var deleted = 0;
    await db.transaction((txn) async {
      await txn.delete(
        'readiness_logs',
        where: 'shelter_id = ?',
        whereArgs: [shelterId],
      );
      deleted = await txn.delete(
        'shelters',
        where: 'shelter_id = ?',
        whereArgs: [shelterId],
      );
    });
    return deleted > 0;
  }

  void _validateShelter(Shelter shelter) {
    if (shelter.name.trim().isEmpty) {
      throw ArgumentError('Shelter name cannot be empty.');
    }
    if (shelter.district.trim().isEmpty) {
      throw ArgumentError('District cannot be empty.');
    }
    if (shelter.contactPhone.trim().isEmpty) {
      throw ArgumentError('Contact phone cannot be empty.');
    }
    final lat = shelter.latitude;
    final lng = shelter.longitude;
    if (lat != null && (lat < -90 || lat > 90)) {
      throw ArgumentError('Latitude must be between -90 and 90.');
    }
    if (lng != null && (lng < -180 || lng > 180)) {
      throw ArgumentError('Longitude must be between -180 and 180.');
    }
    if (shelter.capacity < 1) {
      throw ArgumentError('Capacity must be at least 1.');
    }
    if (shelter.occupied < 0 || shelter.occupied > shelter.capacity) {
      throw ArgumentError('Occupied must be between 0 and the capacity.');
    }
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
// END OF FILE
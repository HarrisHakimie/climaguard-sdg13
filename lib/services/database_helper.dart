import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/readiness_log_model.dart';
import '../models/registration_details.dart';
import '../models/shelter_model.dart';
import 'registration_rules.dart';

// Summary numbers for the Readiness screen (no personal data).
class ReadinessStats {
  final int total;
  final double average;
  final int ready;

  const ReadinessStats({
    required this.total,
    required this.average,
    required this.ready,
  });
}

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  // Shared while the database is opening, so screens that ask for it at the
  // same time (all four tabs start together) never open or upgrade it twice.
  static Future<Database>? _opening;

  // Version 4:
  //   - two more sample shelters near UniKL MIIT (the old demo shelters of the
  //     Shelters tab), so the Readiness tab and the Shelters tab use the same
  //     14 centres and the numbers always tally
  // Version 3:
  //   - registration details on every record (age, gender, role in the
  //     household, phone, medical details, emergency contact, special needs)
  //   - shelters get a base_occupied column; occupied is now worked out by
  //     the database: base_occupied + people registered at that shelter
  //   - 12 sample shelters (same data is used by the Readiness and Shelters
  //     tabs) and a shelter_agencies table for the frontliner units
  // Version 2: shelter CRUD and GPS coordinates.
  // Raise this number whenever the schema or sample data changes, and add a
  // step to _upgradeDB so existing phones keep their data.
  static const int _dbVersion = 4;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    try {
      _database = await (_opening ??= _initDB('climaguard.db'));
    } catch (_) {
      _opening = null;
      rethrow;
    }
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

  // Columns added to readiness_logs in version 3. The same list is used by
  // CREATE TABLE and by the upgrade, so both give the same table.
  static const List<String> _detailColumnDefs = [
    'age INTEGER NOT NULL DEFAULT 0',
    "gender TEXT NOT NULL DEFAULT ''",
    "household_role TEXT NOT NULL DEFAULT ''",
    "phone TEXT NOT NULL DEFAULT ''",
    "emergency_name TEXT NOT NULL DEFAULT ''",
    "emergency_phone TEXT NOT NULL DEFAULT ''",
    "blood_type TEXT NOT NULL DEFAULT 'Unknown'",
    "medical_conditions TEXT NOT NULL DEFAULT ''",
    "drug_allergies TEXT NOT NULL DEFAULT ''",
    "current_medication TEXT NOT NULL DEFAULT ''",
    "special_diet TEXT NOT NULL DEFAULT ''",
    'special_oku INTEGER NOT NULL DEFAULT 0',
    'special_pregnant INTEGER NOT NULL DEFAULT 0',
    'special_infant INTEGER NOT NULL DEFAULT 0',
    'special_elderly INTEGER NOT NULL DEFAULT 0',
  ];

  Future<void> _createDB(Database db, int version) async {
    // 1. Evacuation centres (shelters)
    await db.execute('''
      CREATE TABLE shelters (
        shelter_id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        district TEXT NOT NULL,
        capacity INTEGER NOT NULL,
        base_occupied INTEGER NOT NULL DEFAULT 0,
        occupied INTEGER NOT NULL,
        contact_phone TEXT NOT NULL,
        status TEXT NOT NULL,
        latitude REAL,
        longitude REAL
      )
    ''');

    // 2. Registrations and readiness records (FK to shelters)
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
        ${_detailColumnDefs.join(',\n        ')},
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

    // 5. Frontliner agencies present at each shelter
    await _createAgencyTable(db);

    // Triggers keep shelters.occupied and shelters.status correct
    await _createTriggers(db);

    await _seedInitialData(db);
  }

  Future<void> _createAgencyTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS shelter_agencies (
        shelter_id INTEGER NOT NULL,
        agency TEXT NOT NULL,
        PRIMARY KEY (shelter_id, agency),
        FOREIGN KEY (shelter_id) REFERENCES shelters (shelter_id) ON DELETE CASCADE
      )
    ''');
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
          _shelterColumns(_sampleShelters[i], withBase: false),
          where: 'shelter_id = ? AND name = ?',
          whereArgs: [i + 1, oldNames[i]],
        );
      }

      // Add the 4th sample shelter if it is not in the table yet.
      await _insertSampleIfMissing(db, _sampleShelters[3], withBase: false);
    }

    if (oldVersion < 3) {
      // Shelters: the old fixed occupied number becomes the base number.
      await db.execute(
          'ALTER TABLE shelters ADD COLUMN base_occupied INTEGER NOT NULL DEFAULT 0');
      await db.execute('UPDATE shelters SET base_occupied = occupied');

      // Records: registration details (old records get empty defaults).
      for (final definition in _detailColumnDefs) {
        await db.execute('ALTER TABLE readiness_logs ADD COLUMN $definition');
      }

      await _createAgencyTable(db);
      await _createTriggers(db);

      // The other sample shelters and the agencies of every sample shelter.
      for (final sample in _sampleShelters) {
        await _insertSampleIfMissing(db, sample, withBase: true);
      }
      await _seedAgencies(db);

      // Count the people who already registered before this upgrade.
      await _recalcShelters(db, '1 = 1');
    }

    if (oldVersion < 4) {
      // Only the two new sample shelters are added. A shelter that an admin
      // deleted earlier is not brought back, and nothing is overwritten.
      final newSamples = _sampleShelters.sublist(_firstVersion4Sample);
      for (final sample in newSamples) {
        await _insertSampleIfMissing(db, sample, withBase: true);
      }
      await _seedAgencies(db, newSamples);
      await _recalcShelters(db, '1 = 1');
    }
  }

  // ---------- Occupancy rules (done by the database) ----------
  // occupied = base_occupied + sum of household sizes registered at the
  // shelter, never more than the capacity.
  // status   = Full / Limited (85% or more) / Open (same rule as
  //            shelterStatusFor below).
  static List<String> _recalcStatements(String where) => [
        '''UPDATE shelters SET occupied = MIN(capacity, base_occupied +
             COALESCE((SELECT SUM(household_size) FROM readiness_logs
                       WHERE readiness_logs.shelter_id = shelters.shelter_id), 0))
           WHERE $where''',
        '''UPDATE shelters SET status = CASE
             WHEN capacity <= 0 OR occupied >= capacity THEN 'Full'
             WHEN occupied * 100 >= capacity * 85 THEN 'Limited'
             ELSE 'Open' END
           WHERE $where''',
      ];

  Future<void> _recalcShelters(DatabaseExecutor db, String where) async {
    for (final statement in _recalcStatements(where)) {
      await db.execute(statement);
    }
  }

  Future<void> _createTriggers(DatabaseExecutor db) async {
    String body(List<String> conditions) => conditions
        .expand(_recalcStatements)
        .map((statement) => '$statement;')
        .join('\n');

    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_logs_after_insert
      AFTER INSERT ON readiness_logs
      BEGIN
        ${body(['shelter_id = NEW.shelter_id'])}
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_logs_after_update
      AFTER UPDATE ON readiness_logs
      BEGIN
        ${body(['shelter_id = OLD.shelter_id', 'shelter_id = NEW.shelter_id'])}
      END
    ''');
    await db.execute('''
      CREATE TRIGGER IF NOT EXISTS trg_logs_after_delete
      AFTER DELETE ON readiness_logs
      BEGIN
        ${body(['shelter_id = OLD.shelter_id'])}
      END
    ''');
  }

  // ---------- Sample data ----------
  // 14 sample evacuation centres around Ampang, Cheras and KL (the last two
  // are near UniKL MIIT, used for the demo).
  // They are sample data for testing and screenshots: names, coordinates and
  // phone numbers are not official. base_occupied = people already inside
  // before anyone registers in the app. agencies = frontliner units on duty
  // (pdrm, bomba, apm, jkm, kkm), shown in the Shelters tab.
  static const List<Map<String, Object>> _sampleShelters = [
    {
      'name': 'Dewan Komuniti Ampang Jaya',
      'district': 'Ampang Jaya, Selangor',
      'capacity': 350,
      'base_occupied': 120,
      'contact_phone': '03-4296 8100',
      'latitude': 3.1478,
      'longitude': 101.7618,
      'agencies': ['pdrm', 'bomba', 'apm', 'jkm', 'kkm'],
    },
    {
      'name': 'SK Taman Kosas Relief Hall',
      'district': 'Ampang, Selangor',
      'capacity': 220,
      'base_occupied': 190,
      'contact_phone': '03-4256 3120',
      'latitude': 3.1364,
      'longitude': 101.7732,
      'agencies': ['pdrm', 'apm', 'jkm'],
    },
    {
      'name': 'Kompleks Sukan Pandan Indah',
      'district': 'Pandan Indah, Selangor',
      'capacity': 400,
      'base_occupied': 0,
      'contact_phone': '03-9200 4410',
      'latitude': 3.1287,
      'longitude': 101.7586,
      'agencies': ['pdrm', 'bomba', 'kkm'],
    },
    {
      'name': 'Pusat Pemindahan Keramat AU2',
      'district': 'Setiawangsa, KL',
      'capacity': 280,
      'base_occupied': 280,
      'contact_phone': '03-4251 9088',
      'latitude': 3.1731,
      'longitude': 101.7412,
      'agencies': ['pdrm', 'bomba', 'apm', 'jkm'],
    },
    {
      'name': 'Dewan Serbaguna Taman Melawati',
      'district': 'Taman Melawati, KL',
      'capacity': 300,
      'base_occupied': 60,
      'contact_phone': '03-0000 0105',
      'latitude': 3.2147,
      'longitude': 101.7517,
      'agencies': ['pdrm', 'bomba', 'apm', 'jkm'],
    },
    {
      'name': 'Dewan Komuniti Bandar Tun Razak',
      'district': 'Cheras, KL',
      'capacity': 500,
      'base_occupied': 0,
      'contact_phone': '03-0000 0106',
      'latitude': 3.0897,
      'longitude': 101.7183,
      'agencies': ['pdrm', 'bomba', 'apm', 'kkm'],
    },
    {
      'name': 'Dewan Serbaguna Taman Connaught',
      'district': 'Cheras, KL',
      'capacity': 260,
      'base_occupied': 235,
      'contact_phone': '03-0000 0107',
      'latitude': 3.0894,
      'longitude': 101.7387,
      'agencies': ['pdrm', 'apm', 'jkm'],
    },
    {
      'name': 'Dewan Komuniti Taman Maluri',
      'district': 'Cheras, KL',
      'capacity': 320,
      'base_occupied': 40,
      'contact_phone': '03-0000 0108',
      'latitude': 3.1231,
      'longitude': 101.7276,
      'agencies': ['pdrm', 'bomba', 'jkm', 'kkm'],
    },
    {
      'name': 'SMK Pandan Perdana Relief Hall',
      'district': 'Pandan Perdana, KL',
      'capacity': 240,
      'base_occupied': 120,
      'contact_phone': '03-0000 0109',
      'latitude': 3.1347,
      'longitude': 101.7458,
      'agencies': ['pdrm', 'bomba', 'apm'],
    },
    {
      'name': "Dewan Serbaguna Dato' Ahmad Razali",
      'district': 'Ampang, Selangor',
      'capacity': 380,
      'base_occupied': 95,
      'contact_phone': '03-0000 0110',
      'latitude': 3.1627,
      'longitude': 101.7563,
      'agencies': ['pdrm', 'bomba', 'apm', 'jkm', 'kkm'],
    },
    {
      'name': 'Dewan Serbaguna Wangsa Maju Seksyen 2',
      'district': 'Wangsa Maju, KL',
      'capacity': 450,
      'base_occupied': 30,
      'contact_phone': '03-0000 0111',
      'latitude': 3.2008,
      'longitude': 101.7352,
      'agencies': ['pdrm', 'bomba', 'apm', 'jkm', 'kkm'],
    },
    {
      'name': 'Dewan Komuniti Kampung Baru',
      'district': 'Kampung Baru, KL',
      'capacity': 180,
      'base_occupied': 0,
      'contact_phone': '03-0000 0112',
      'latitude': 3.1667,
      'longitude': 101.7078,
      'agencies': ['pdrm', 'bomba', 'jkm', 'kkm'],
    },
    // ----- added in version 4 (see _firstVersion4Sample) -----
    {
      'name': 'UniKL MIIT Dewan & Assembly Hall',
      'district': '1016 Jalan Sultan Ismail, KL',
      'capacity': 250,
      'base_occupied': 0,
      'contact_phone': '03-2175 4000',
      'latitude': 3.15933,
      'longitude': 101.70137,
      'agencies': ['apm', 'pdrm', 'kkm'],
    },
    {
      'name': 'Dewan Sultan Sulaiman Relief Point',
      'district': 'Kampung Baru, KL',
      'capacity': 300,
      'base_occupied': 0,
      'contact_phone': '03-2698 1100',
      'latitude': 3.16216,
      'longitude': 101.70013,
      'agencies': ['jkm', 'apm', 'bomba'],
    },
  ];

  // Position in _sampleShelters of the first shelter added in version 4.
  static const int _firstVersion4Sample = 12;

  // Status rule (same as the Shelters tab):
  // Full when no space left, Limited from 85% occupied, otherwise Open.
  static String shelterStatusFor(int capacity, int occupied) {
    if (capacity <= 0 || occupied >= capacity) return 'Full';
    if (occupied / capacity >= 0.85) return 'Limited';
    return 'Open';
  }

  // Columns of one sample shelter. withBase is false only while upgrading
  // from version 1, when the base_occupied column does not exist yet.
  static Map<String, Object?> _shelterColumns(
    Map<String, Object> sample, {
    required bool withBase,
  }) {
    final capacity = sample['capacity'] as int;
    final base = sample['base_occupied'] as int;
    return {
      'name': sample['name'],
      'district': sample['district'],
      'capacity': capacity,
      if (withBase) 'base_occupied': base,
      'occupied': base,
      'contact_phone': sample['contact_phone'],
      'status': shelterStatusFor(capacity, base),
      'latitude': sample['latitude'],
      'longitude': sample['longitude'],
    };
  }

  // Inserts a sample shelter only if no shelter has that name yet,
  // so nothing an admin added or edited is overwritten.
  Future<void> _insertSampleIfMissing(
    DatabaseExecutor db,
    Map<String, Object> sample, {
    required bool withBase,
  }) async {
    final row = _shelterColumns(sample, withBase: withBase);
    final columns = row.keys.toList();
    final marks = columns.map((_) => '?').join(', ');
    await db.rawInsert(
      'INSERT INTO shelters (${columns.join(', ')}) '
      'SELECT $marks WHERE NOT EXISTS (SELECT 1 FROM shelters WHERE name = ?)',
      [...row.values, sample['name']],
    );
  }

  Future<void> _seedAgencies(
    DatabaseExecutor db, [
    List<Map<String, Object>>? samples,
  ]) async {
    for (final sample in samples ?? _sampleShelters) {
      final agencies = List<String>.from(sample['agencies'] as List);
      for (final agency in agencies) {
        await db.rawInsert(
          'INSERT OR IGNORE INTO shelter_agencies (shelter_id, agency) '
          'SELECT shelter_id, ? FROM shelters WHERE name = ?',
          [agency, sample['name']],
        );
      }
    }
  }

  Future<void> _seedInitialData(Database db) async {
    for (final sample in _sampleShelters) {
      await db.insert('shelters', _shelterColumns(sample, withBase: true));
    }
    await _seedAgencies(db);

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

    // One sample registration (the trigger adds its 4 people to shelter 2)
    final sampleLog = ReadinessLog(
      userName: 'Aiman Hakim',
      householdSize: 4,
      waterChecked: true,
      foodChecked: true,
      firstAidChecked: true,
      powerbankChecked: true,
      docsChecked: false,
      readinessScore: 80.0,
      riskTier: 'Ready',
      shelterId: 2,
      updatedAt: '2026-12-16 05:00',
      details: const RegistrationDetails(
        age: 38,
        gender: 'Male',
        householdRole: 'Father',
        phone: '012-345 6789',
        emergencyName: 'Nur Aisyah',
        emergencyPhone: '013-456 7890',
        bloodType: 'O+',
        medicalConditions: 'Asthma',
        drugAllergies: 'Penicillin',
        currentMedication: 'Salbutamol inhaler',
        specialInfant: true,
      ),
    );
    await db.insert('readiness_logs', sampleLog.toMap());
  }

  // ==================== CRUD: SHELTERS ====================

  // Reads shelters (with registered people and agencies).
  // where / args are optional, for example 's.shelter_id = ?'.
  Future<List<Shelter>> _loadShelters({
    String? where,
    List<Object?> args = const [],
  }) async {
    final db = await instance.database;
    final rows = await db.rawQuery('''
      SELECT s.*,
             COALESCE((SELECT SUM(l.household_size) FROM readiness_logs l
                       WHERE l.shelter_id = s.shelter_id), 0) AS registered_people
      FROM shelters s
      ${where == null ? '' : 'WHERE $where'}
      ORDER BY s.shelter_id ASC
    ''', args);

    final agencyRows = await db.query(
      'shelter_agencies',
      orderBy: 'shelter_id ASC, agency ASC',
    );
    final agenciesByShelter = <int, List<String>>{};
    for (final row in agencyRows) {
      agenciesByShelter
          .putIfAbsent(row['shelter_id'] as int, () => <String>[])
          .add(row['agency'] as String);
    }

    return rows
        .map((row) => Shelter.fromMap(
              row,
              agencies: agenciesByShelter[row['shelter_id'] as int] ??
                  const <String>[],
            ))
        .toList();
  }

  // READ all shelters
  Future<List<Shelter>> getAllShelters() => _loadShelters();

  // READ one shelter (null if it does not exist)
  Future<Shelter?> getShelterById(int shelterId) async {
    final result = await _loadShelters(
      where: 's.shelter_id = ?',
      args: [shelterId],
    );
    if (result.isEmpty) return null;
    return result.first;
  }

  // CREATE a shelter. Returns the new shelter_id.
  // A new shelter has no registrations, so occupied = baseOccupied.
  // Throws ArgumentError (use e.message) when the values are not valid.
  Future<int> insertShelter(Shelter shelter) async {
    _validateShelter(shelter);
    final db = await instance.database;
    final map = shelter.toMap();
    map.remove('shelter_id');
    map['occupied'] = shelter.baseOccupied;
    map['status'] = shelterStatusFor(shelter.capacity, shelter.baseOccupied);
    return await db.insert('shelters', map);
  }

  // UPDATE a shelter. Returns how many rows changed (1 = success).
  // occupied and status are worked out again from the base number and the
  // registered people.
  // Throws ArgumentError (use e.message) when the values are not valid.
  Future<int> updateShelter(Shelter shelter) async {
    if (shelter.shelterId == null) {
      throw ArgumentError('Shelter ID is missing.');
    }
    _validateShelter(shelter);
    final db = await instance.database;
    final map = shelter.toMap();
    map.remove('occupied');
    map.remove('status');
    return await db.transaction<int>((txn) async {
      final changed = await txn.update(
        'shelters',
        map,
        where: 'shelter_id = ?',
        whereArgs: [shelter.shelterId],
      );
      await _recalcShelters(txn, 'shelter_id = ${shelter.shelterId}');
      return changed;
    });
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
    if (shelter.baseOccupied < 0 ||
        shelter.baseOccupied > shelter.capacity) {
      throw ArgumentError('Base occupancy must be between 0 and the capacity.');
    }
  }

  // ==================== CRUD: READINESS LOGS ====================

  // CREATE a registration. Checks the values and that the shelter has enough
  // space for the whole household.
  // Throws ArgumentError (use e.message) when something is not valid.
  Future<int> insertReadinessLog(ReadinessLog log) async {
    _validateLog(log);
    final db = await instance.database;
    return await db.transaction<int>((txn) async {
      await _assertSpace(txn, log.shelterId, log.householdSize);
      return await txn.insert('readiness_logs', log.toMap());
    });
  }

  // READ all registrations (admin panel)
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

  // Summary numbers only (count, average score, how many are Ready).
  // The user screen uses this so it never loads other people's details.
  Future<ReadinessStats> getReadinessStats() async {
    final db = await instance.database;
    final result = await db.rawQuery('''
      SELECT COUNT(*) AS total,
             COALESCE(AVG(readiness_score), 0) AS average,
             COALESCE(SUM(CASE WHEN risk_tier = 'Ready' THEN 1 ELSE 0 END), 0)
               AS ready
      FROM readiness_logs
    ''');
    final row = result.first;
    return ReadinessStats(
      total: (row['total'] as int?) ?? 0,
      average: ((row['average'] as num?) ?? 0).toDouble(),
      ready: (row['ready'] as int?) ?? 0,
    );
  }

  // UPDATE a registration. Space is only checked when the household gets
  // bigger or the record moves to another shelter.
  // Throws ArgumentError (use e.message) when something is not valid.
  Future<int> updateReadinessLog(ReadinessLog log) async {
    if (log.logId == null) {
      throw ArgumentError('Record ID is missing.');
    }
    _validateLog(log);
    final db = await instance.database;
    return await db.transaction<int>((txn) async {
      final old = await txn.query(
        'readiness_logs',
        columns: ['shelter_id', 'household_size'],
        where: 'log_id = ?',
        whereArgs: [log.logId],
        limit: 1,
      );
      if (old.isEmpty) return 0;

      final oldShelterId = old.first['shelter_id'] as int;
      final oldHousehold = old.first['household_size'] as int;
      if (log.shelterId != oldShelterId || log.householdSize > oldHousehold) {
        await _assertSpace(
          txn,
          log.shelterId,
          log.householdSize,
          excludeLogId: log.logId,
        );
      }

      return await txn.update(
        'readiness_logs',
        log.toMap(),
        where: 'log_id = ?',
        whereArgs: [log.logId],
      );
    });
  }

  // DELETE a registration (the trigger gives the space back to the shelter)
  Future<int> deleteReadinessLog(int logId) async {
    final db = await instance.database;
    return await db.delete(
      'readiness_logs',
      where: 'log_id = ?',
      whereArgs: [logId],
    );
  }

  // Throws when the shelter does not exist or has less free space than
  // `people`. excludeLogId leaves one record out of the count (used when
  // that same record is being edited).
  Future<void> _assertSpace(
    DatabaseExecutor db,
    int shelterId,
    int people, {
    int? excludeLogId,
  }) async {
    final rows = await db.rawQuery('''
      SELECT s.name, s.capacity, s.base_occupied,
             COALESCE((SELECT SUM(l.household_size) FROM readiness_logs l
                       WHERE l.shelter_id = s.shelter_id
                         AND l.log_id IS NOT ?), 0) AS others
      FROM shelters s
      WHERE s.shelter_id = ?
    ''', [excludeLogId, shelterId]);

    if (rows.isEmpty) {
      throw ArgumentError('The selected evacuation centre does not exist.');
    }
    final row = rows.first;
    final free = (row['capacity'] as int) -
        (row['base_occupied'] as int) -
        (row['others'] as int);
    if (people > free) {
      final left = free < 0 ? 0 : free;
      throw ArgumentError(
          'Not enough space at "${row['name']}": $left spaces left, '
          '$people needed.');
    }
  }

  // Checks the values that are present. Whether every detail is filled in is
  // checked by the forms (old records from version 2 have empty details).
  void _validateLog(ReadinessLog log) {
    final d = log.details;
    final name = log.userName.trim();
    if (name.isEmpty) {
      throw ArgumentError('Name cannot be empty.');
    }
    if (name.length > RegistrationRules.maxNameLength) {
      throw ArgumentError(
          'Name must be at most ${RegistrationRules.maxNameLength} characters.');
    }
    if (log.householdSize < RegistrationRules.minHousehold ||
        log.householdSize > RegistrationRules.maxHousehold) {
      throw ArgumentError('Household size must be between '
          '${RegistrationRules.minHousehold} and '
          '${RegistrationRules.maxHousehold}.');
    }
    if (d.age != 0 &&
        (d.age < RegistrationRules.minAge || d.age > RegistrationRules.maxAge)) {
      throw ArgumentError('Age must be between ${RegistrationRules.minAge} '
          'and ${RegistrationRules.maxAge}.');
    }
    if (d.gender.isNotEmpty && !RegistrationRules.genders.contains(d.gender)) {
      throw ArgumentError('Gender is not valid.');
    }
    if (d.householdRole.isNotEmpty &&
        !RegistrationRules.roles.contains(d.householdRole)) {
      throw ArgumentError('Role in the household is not valid.');
    }
    if (!RegistrationRules.bloodTypes.contains(d.bloodType)) {
      throw ArgumentError('Blood type is not valid.');
    }
    if (d.phone.isNotEmpty && !RegistrationRules.isValidPhone(d.phone)) {
      throw ArgumentError('Phone number is not valid.');
    }
    if (d.emergencyPhone.isNotEmpty &&
        !RegistrationRules.isValidPhone(d.emergencyPhone)) {
      throw ArgumentError('Emergency contact phone number is not valid.');
    }
    if (d.phone.isNotEmpty &&
        d.emergencyPhone.isNotEmpty &&
        RegistrationRules.samePhone(d.phone, d.emergencyPhone)) {
      throw ArgumentError(
          'The emergency contact must have a different phone number.');
    }
    final notes = [
      d.emergencyName,
      d.medicalConditions,
      d.drugAllergies,
      d.currentMedication,
      d.specialDiet,
    ];
    if (notes.any((text) => text.length > RegistrationRules.maxNoteLength)) {
      throw ArgumentError('Each note must be at most '
          '${RegistrationRules.maxNoteLength} characters.');
    }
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

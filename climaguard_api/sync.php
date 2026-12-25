<?php
// ClimaGuard sync API (XAMPP: Apache + PHP + MySQL).
// The app sends its changes here and gets the shared data back, so the phone
// and the web version always show the same registrations and numbers.
// Put this folder in C:\xampp\htdocs\climaguard_api
// The database and its tables are created automatically on the first request.

const DB_HOST = '127.0.0.1';
const DB_PORT = 3306;
const DB_USER = 'root';   // XAMPP default
const DB_PASS = '';       // XAMPP default
const DB_NAME = 'climaguard';
const API_KEY = 'climaguard-demo'; // same value as SyncService.apiKey in the app

// column => type. The same names as in the SQLite database of the app.
const SHELTER_COLUMNS = [
    'name' => 'text', 'district' => 'text', 'capacity' => 'int',
    'base_occupied' => 'int', 'contact_phone' => 'text',
    'latitude' => 'real?', 'longitude' => 'real?', 'agencies' => 'text',
];
const LOG_COLUMNS = [
    'shelter_sync_id' => 'text', 'user_name' => 'text', 'household_size' => 'int',
    'water_checked' => 'int', 'food_checked' => 'int', 'first_aid_checked' => 'int',
    'powerbank_checked' => 'int', 'docs_checked' => 'int',
    'readiness_score' => 'real', 'risk_tier' => 'text', 'updated_at' => 'text',
    'age' => 'int', 'gender' => 'text', 'household_role' => 'text', 'phone' => 'text',
    'emergency_name' => 'text', 'emergency_phone' => 'text', 'blood_type' => 'text',
    'medical_conditions' => 'text', 'drug_allergies' => 'text',
    'current_medication' => 'text', 'special_diet' => 'text',
    'special_oku' => 'int', 'special_pregnant' => 'int',
    'special_infant' => 'int', 'special_elderly' => 'int',
];

// The web version runs on another port, so the browser needs these headers.
header('Access-Control-Allow-Origin: *');
header('Access-Control-Allow-Methods: GET, POST, OPTIONS');
header('Access-Control-Allow-Headers: Content-Type');
header('Content-Type: application/json; charset=utf-8');
header('Cache-Control: no-store');

function reply(int $code, array $body): void
{
    http_response_code($code);
    echo json_encode($body, JSON_UNESCAPED_UNICODE);
    exit;
}

function connect(): PDO
{
    $pdo = new PDO(
        'mysql:host=' . DB_HOST . ';port=' . DB_PORT . ';charset=utf8mb4',
        DB_USER,
        DB_PASS,
        [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]
    );
    $exists = $pdo->query("SELECT COUNT(*) FROM information_schema.VIEWS
        WHERE TABLE_SCHEMA = '" . DB_NAME . "' AND TABLE_NAME = 'shelter_occupancy'")->fetchColumn();
    if (!$exists) {
        createSchema($pdo);
    }
    $pdo->exec('USE `' . DB_NAME . '`');
    return $pdo;
}

function createSchema(PDO $pdo): void
{
    $pdo->exec('CREATE DATABASE IF NOT EXISTS `' . DB_NAME . '` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci');
    $pdo->exec('USE `' . DB_NAME . '`');
    $pdo->exec("CREATE TABLE IF NOT EXISTS shelters (
        sync_id VARCHAR(64) NOT NULL PRIMARY KEY,
        name VARCHAR(255) NOT NULL,
        district VARCHAR(255) NOT NULL,
        capacity INT NOT NULL,
        base_occupied INT NOT NULL DEFAULT 0,
        contact_phone VARCHAR(64) NOT NULL,
        latitude DOUBLE NULL,
        longitude DOUBLE NULL,
        agencies VARCHAR(255) NOT NULL DEFAULT ''
    ) ENGINE=InnoDB");
    $pdo->exec("CREATE TABLE IF NOT EXISTS readiness_logs (
        sync_id VARCHAR(64) NOT NULL PRIMARY KEY,
        shelter_sync_id VARCHAR(64) NOT NULL,
        user_name VARCHAR(255) NOT NULL,
        household_size INT NOT NULL,
        water_checked TINYINT NOT NULL,
        food_checked TINYINT NOT NULL,
        first_aid_checked TINYINT NOT NULL,
        powerbank_checked TINYINT NOT NULL,
        docs_checked TINYINT NOT NULL,
        readiness_score DOUBLE NOT NULL,
        risk_tier VARCHAR(64) NOT NULL,
        updated_at VARCHAR(32) NOT NULL,
        age INT NOT NULL DEFAULT 0,
        gender VARCHAR(32) NOT NULL DEFAULT '',
        household_role VARCHAR(64) NOT NULL DEFAULT '',
        phone VARCHAR(64) NOT NULL DEFAULT '',
        emergency_name VARCHAR(255) NOT NULL DEFAULT '',
        emergency_phone VARCHAR(64) NOT NULL DEFAULT '',
        blood_type VARCHAR(16) NOT NULL DEFAULT 'Unknown',
        medical_conditions TEXT NOT NULL,
        drug_allergies TEXT NOT NULL,
        current_medication TEXT NOT NULL,
        special_diet TEXT NOT NULL,
        special_oku TINYINT NOT NULL DEFAULT 0,
        special_pregnant TINYINT NOT NULL DEFAULT 0,
        special_infant TINYINT NOT NULL DEFAULT 0,
        special_elderly TINYINT NOT NULL DEFAULT 0,
        FOREIGN KEY (shelter_sync_id) REFERENCES shelters (sync_id) ON DELETE CASCADE
    ) ENGINE=InnoDB");
    $pdo->exec("CREATE TABLE IF NOT EXISTS sync_meta (
        name VARCHAR(32) NOT NULL PRIMARY KEY,
        value VARCHAR(255) NOT NULL
    ) ENGINE=InnoDB");
    $pdo->exec("INSERT IGNORE INTO sync_meta (name, value) VALUES ('seeded', '0')");
    // For phpMyAdmin: the same numbers as the Shelters tab of the app.
    $pdo->exec("CREATE OR REPLACE VIEW shelter_occupancy AS
        SELECT s.name, s.capacity, s.base_occupied,
               COALESCE(SUM(l.household_size), 0) AS registered_people,
               LEAST(s.capacity, s.base_occupied + COALESCE(SUM(l.household_size), 0)) AS occupied
        FROM shelters s
        LEFT JOIN readiness_logs l ON l.shelter_sync_id = s.sync_id
        GROUP BY s.sync_id, s.name, s.capacity, s.base_occupied");
}

function convert(mixed $value, string $type): mixed
{
    if ($value === null && $type === 'real?') {
        return null;
    }
    return match ($type) {
        'int' => (int) $value,
        'real', 'real?' => (float) $value,
        default => (string) $value,
    };
}

function upsert(PDO $pdo, string $table, array $columns, array $row): void
{
    $names = array_keys($columns);
    $values = [(string) $row['sync_id']];
    foreach ($columns as $name => $type) {
        $values[] = convert($row[$name] ?? null, $type);
    }
    $updates = implode(', ', array_map(fn($n) => "$n = VALUES($n)", $names));
    $marks = implode(', ', array_fill(0, count($values), '?'));
    $pdo->prepare("INSERT INTO $table (sync_id, " . implode(', ', $names) . ")
        VALUES ($marks) ON DUPLICATE KEY UPDATE $updates")->execute($values);
}

function readTable(PDO $pdo, string $table, array $columns): array
{
    $rows = [];
    foreach ($pdo->query("SELECT * FROM $table ORDER BY sync_id") as $row) {
        $clean = ['sync_id' => (string) $row['sync_id']];
        foreach ($columns as $name => $type) {
            $clean[$name] = convert($row[$name], $type);
        }
        $rows[] = $clean;
    }
    return $rows;
}

if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
    http_response_code(204);
    exit;
}

try {
    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        // Open this address in a browser to test the setup. No personal data.
        $pdo = connect();
        reply(200, [
            'ok' => true,
            'message' => 'ClimaGuard API is running',
            'shelters' => (int) $pdo->query('SELECT COUNT(*) FROM shelters')->fetchColumn(),
            'registrations' => (int) $pdo->query('SELECT COUNT(*) FROM readiness_logs')->fetchColumn(),
        ]);
    }

    $input = json_decode(file_get_contents('php://input'), true);
    if (!is_array($input) || ($input['key'] ?? '') !== API_KEY) {
        reply(403, ['ok' => false, 'error' => 'Wrong API key']);
    }

    $pdo = connect();
    $pdo->beginTransaction();
    // Locks this row, so two devices never write at the same moment.
    $seeded = $pdo->query("SELECT value FROM sync_meta WHERE name = 'seeded' FOR UPDATE")->fetchColumn() === '1';
    $seeding = !$seeded && !empty($input['seed']);

    if (!$seeded && !$seeding) {
        // Empty database: ask the first device to send everything it has.
        $pdo->commit();
        reply(200, ['ok' => true, 'seeded' => false]);
    }

    // Two devices can offer their first data at the same time. Only the first
    // one is used. The other one gets the shared data back.
    if ($seeding || empty($input['seed'])) {
        foreach ($input['shelters'] ?? [] as $row) {
            upsert($pdo, 'shelters', SHELTER_COLUMNS, $row);
        }
        $hasShelter = $pdo->prepare('SELECT COUNT(*) FROM shelters WHERE sync_id = ?');
        foreach ($input['logs'] ?? [] as $row) {
            $hasShelter->execute([(string) $row['shelter_sync_id']]);
            // The centre was deleted on another device: skip the record.
            if ($hasShelter->fetchColumn()) {
                upsert($pdo, 'readiness_logs', LOG_COLUMNS, $row);
            }
        }
        $deleteLog = $pdo->prepare('DELETE FROM readiness_logs WHERE sync_id = ?');
        foreach ($input['deleted_logs'] ?? [] as $id) {
            $deleteLog->execute([(string) $id]);
        }
        $deleteShelter = $pdo->prepare('DELETE FROM shelters WHERE sync_id = ?');
        foreach ($input['deleted_shelters'] ?? [] as $id) {
            $deleteShelter->execute([(string) $id]);
        }
    }
    if ($seeding) {
        $pdo->exec("UPDATE sync_meta SET value = '1' WHERE name = 'seeded'");
    }

    $data = [
        'shelters' => readTable($pdo, 'shelters', SHELTER_COLUMNS),
        'logs' => readTable($pdo, 'readiness_logs', LOG_COLUMNS),
    ];
    $pdo->commit();

    // Nothing new since the last time: send only the short answer.
    $hash = md5(json_encode($data));
    $answer = ['ok' => true, 'seeded' => true, 'applied' => $seeding || empty($input['seed']), 'hash' => $hash];
    reply(200, ($input['hash'] ?? '') === $hash ? $answer : $answer + $data);
} catch (Throwable $e) {
    if (isset($pdo) && $pdo->inTransaction()) {
        $pdo->rollBack();
    }
    reply(500, ['ok' => false, 'error' => $e->getMessage()]);
}

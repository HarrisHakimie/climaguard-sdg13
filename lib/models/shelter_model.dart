// One evacuation centre (PPS).
//
// How the numbers fit together (database version 3):
//   occupied = baseOccupied + people registered at this centre (capped at capacity)
// baseOccupied is set by the admin (people already inside, walk-ins).
// Registered people come from the readiness records (sum of household size).
// The database keeps occupied and status up to date by itself, so the
// Readiness tab and the Shelters tab always show the same numbers.
class Shelter {
  final int? shelterId;
  final String name;
  final String district;
  final int capacity;
  final int baseOccupied;
  final int occupied;
  final String contactPhone;
  final String status;
  final double? latitude;
  final double? longitude;
  // People registered through the app (read only, filled by getAllShelters)
  final int registeredPeople;
  // Frontliner agency keys: pdrm, bomba, apm, jkm, kkm (read only)
  final List<String> agencies;

  Shelter({
    this.shelterId,
    required this.name,
    required this.district,
    required this.capacity,
    required this.baseOccupied,
    required this.occupied,
    required this.contactPhone,
    required this.status,
    this.latitude,
    this.longitude,
    this.registeredPeople = 0,
    this.agencies = const [],
  });

  int get spacesLeft => (capacity - occupied).clamp(0, capacity);

  Map<String, dynamic> toMap() {
    return {
      'shelter_id': shelterId,
      'name': name,
      'district': district,
      'capacity': capacity,
      'base_occupied': baseOccupied,
      'occupied': occupied,
      'contact_phone': contactPhone,
      'status': status,
      'latitude': latitude,
      'longitude': longitude,
    };
  }

  factory Shelter.fromMap(Map<String, dynamic> map,
      {List<String> agencies = const []}) {
    return Shelter(
      shelterId: map['shelter_id'] as int?,
      name: map['name'] as String,
      district: map['district'] as String,
      capacity: map['capacity'] as int,
      baseOccupied: (map['base_occupied'] as int?) ?? 0,
      occupied: map['occupied'] as int,
      contactPhone: map['contact_phone'] as String,
      status: map['status'] as String,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      registeredPeople: (map['registered_people'] as int?) ?? 0,
      agencies: agencies,
    );
  }
}
// END OF FILE

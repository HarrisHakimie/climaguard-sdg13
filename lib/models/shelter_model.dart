class Shelter {
  final int? shelterId;
  final String name;
  final String district;
  final int capacity;
  final int occupied;
  final String contactPhone;
  final String status;
  final double? latitude;
  final double? longitude;

  Shelter({
    this.shelterId,
    required this.name,
    required this.district,
    required this.capacity,
    required this.occupied,
    required this.contactPhone,
    required this.status,
    this.latitude,
    this.longitude,
  });

  Map<String, dynamic> toMap() {
    return {
      'shelter_id': shelterId,
      'name': name,
      'district': district,
      'capacity': capacity,
      'occupied': occupied,
      'contact_phone': contactPhone,
      'status': status,
      'latitude': latitude,
      'longitude': longitude,
    };
  }

  factory Shelter.fromMap(Map<String, dynamic> map) {
    return Shelter(
      shelterId: map['shelter_id'] as int?,
      name: map['name'] as String,
      district: map['district'] as String,
      capacity: map['capacity'] as int,
      occupied: map['occupied'] as int,
      contactPhone: map['contact_phone'] as String,
      status: map['status'] as String,
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
    );
  }
}
// END OF FILE
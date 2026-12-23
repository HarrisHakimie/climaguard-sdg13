// Personal and medical details collected when a household registers.
// Stored in the same row as the readiness record (table readiness_logs).
// Old records from database version 2 have no details, so every field has
// an empty default (age 0 means "not recorded").
class RegistrationDetails {
  final int age;
  final String gender;
  final String householdRole;
  final String phone;
  final String emergencyName;
  final String emergencyPhone;
  final String bloodType;
  // Empty text means "none".
  final String medicalConditions;
  final String drugAllergies;
  final String currentMedication;
  final String specialDiet;
  // Household needs: OKU member, pregnant, infant, elderly
  final bool specialOku;
  final bool specialPregnant;
  final bool specialInfant;
  final bool specialElderly;

  const RegistrationDetails({
    this.age = 0,
    this.gender = '',
    this.householdRole = '',
    this.phone = '',
    this.emergencyName = '',
    this.emergencyPhone = '',
    this.bloodType = 'Unknown',
    this.medicalConditions = '',
    this.drugAllergies = '',
    this.currentMedication = '',
    this.specialDiet = '',
    this.specialOku = false,
    this.specialPregnant = false,
    this.specialInfant = false,
    this.specialElderly = false,
  });

  bool get hasAllergy => drugAllergies.trim().isNotEmpty;
  bool get hasCondition => medicalConditions.trim().isNotEmpty;
  bool get takesMedication => currentMedication.trim().isNotEmpty;
  bool get hasSpecialNeeds =>
      specialOku || specialPregnant || specialInfant || specialElderly;

  // English labels of the ticked household needs
  List<String> get specialNeedLabels => [
        if (specialOku) 'OKU',
        if (specialPregnant) 'Pregnant',
        if (specialInfant) 'Infant',
        if (specialElderly) 'Elderly',
      ];

  Map<String, dynamic> toMap() {
    return {
      'age': age,
      'gender': gender,
      'household_role': householdRole,
      'phone': phone,
      'emergency_name': emergencyName,
      'emergency_phone': emergencyPhone,
      'blood_type': bloodType,
      'medical_conditions': medicalConditions,
      'drug_allergies': drugAllergies,
      'current_medication': currentMedication,
      'special_diet': specialDiet,
      'special_oku': specialOku ? 1 : 0,
      'special_pregnant': specialPregnant ? 1 : 0,
      'special_infant': specialInfant ? 1 : 0,
      'special_elderly': specialElderly ? 1 : 0,
    };
  }

  factory RegistrationDetails.fromMap(Map<String, dynamic> map) {
    return RegistrationDetails(
      age: (map['age'] as int?) ?? 0,
      gender: (map['gender'] as String?) ?? '',
      householdRole: (map['household_role'] as String?) ?? '',
      phone: (map['phone'] as String?) ?? '',
      emergencyName: (map['emergency_name'] as String?) ?? '',
      emergencyPhone: (map['emergency_phone'] as String?) ?? '',
      bloodType: (map['blood_type'] as String?) ?? 'Unknown',
      medicalConditions: (map['medical_conditions'] as String?) ?? '',
      drugAllergies: (map['drug_allergies'] as String?) ?? '',
      currentMedication: (map['current_medication'] as String?) ?? '',
      specialDiet: (map['special_diet'] as String?) ?? '',
      specialOku: ((map['special_oku'] as int?) ?? 0) == 1,
      specialPregnant: ((map['special_pregnant'] as int?) ?? 0) == 1,
      specialInfant: ((map['special_infant'] as int?) ?? 0) == 1,
      specialElderly: ((map['special_elderly'] as int?) ?? 0) == 1,
    );
  }
}
// END OF FILE

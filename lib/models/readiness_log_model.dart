import 'registration_details.dart';

// One registration: who registered, their household, their checklist
// and the readiness score. One row in the table readiness_logs.
class ReadinessLog {
  final int? logId;
  final String userName;
  final int householdSize;
  final bool waterChecked;
  final bool foodChecked;
  final bool firstAidChecked;
  final bool powerbankChecked;
  final bool docsChecked;
  final double readinessScore;
  final String riskTier;
  final int shelterId;
  final String? shelterName;
  final String updatedAt;
  // Age, gender, role, phone, medical details, emergency contact (database v3)
  final RegistrationDetails details;

  ReadinessLog({
    this.logId,
    required this.userName,
    required this.householdSize,
    required this.waterChecked,
    required this.foodChecked,
    required this.firstAidChecked,
    required this.powerbankChecked,
    required this.docsChecked,
    required this.readinessScore,
    required this.riskTier,
    required this.shelterId,
    this.shelterName,
    required this.updatedAt,
    this.details = const RegistrationDetails(),
  });

  Map<String, dynamic> toMap() {
    return {
      'log_id': logId,
      'user_name': userName,
      'household_size': householdSize,
      'water_checked': waterChecked ? 1 : 0,
      'food_checked': foodChecked ? 1 : 0,
      'first_aid_checked': firstAidChecked ? 1 : 0,
      'powerbank_checked': powerbankChecked ? 1 : 0,
      'docs_checked': docsChecked ? 1 : 0,
      'readiness_score': readinessScore,
      'risk_tier': riskTier,
      'shelter_id': shelterId,
      'updated_at': updatedAt,
      ...details.toMap(),
    };
  }

  factory ReadinessLog.fromMap(Map<String, dynamic> map) {
    return ReadinessLog(
      logId: map['log_id'] as int?,
      userName: map['user_name'] as String,
      householdSize: map['household_size'] as int,
      waterChecked: (map['water_checked'] as int) == 1,
      foodChecked: (map['food_checked'] as int) == 1,
      firstAidChecked: (map['first_aid_checked'] as int) == 1,
      powerbankChecked: (map['powerbank_checked'] as int) == 1,
      docsChecked: (map['docs_checked'] as int) == 1,
      readinessScore: (map['readiness_score'] as num).toDouble(),
      riskTier: map['risk_tier'] as String,
      shelterId: map['shelter_id'] as int,
      shelterName: map['shelter_name'] as String?,
      updatedAt: map['updated_at'] as String,
      details: RegistrationDetails.fromMap(map),
    );
  }
}
// END OF FILE

// Rules and fixed option lists for the registration details.
// Used by the Readiness form, the admin edit sheet and the database layer,
// so every screen checks the same limits.
class RegistrationRules {
  static const int minAge = 1;
  static const int maxAge = 120;
  static const int minHousehold = 1;
  static const int maxHousehold = 30;
  static const int maxNameLength = 60;
  static const int maxNoteLength = 150;

  // The values stored in the database are always these English words.
  // The Readiness screen shows a Malay label for each one.
  static const List<String> genders = ['Male', 'Female'];

  static const List<String> roles = [
    'Father',
    'Mother',
    'Son',
    'Daughter',
    'Grandfather',
    'Grandmother',
    'Guardian',
    'Other',
  ];

  static const List<String> bloodTypes = [
    'Unknown',
    'A+',
    'A-',
    'B+',
    'B-',
    'AB+',
    'AB-',
    'O+',
    'O-',
  ];

  // Phone number: 8 to 13 digits, may start with +, spaces and dashes allowed.
  // Examples: 012-345 6789, +60123456789, 03-4296 8100
  static bool isValidPhone(String value) {
    final compact = value.trim().replaceAll(RegExp(r'[\s\-]'), '');
    return RegExp(r'^\+?[0-9]{8,13}$').hasMatch(compact);
  }

  // Digits only, with a leading 60 treated as 0, so that
  // +6012-345 6789 and 012-345 6789 count as the same number.
  static String normalizePhone(String value) {
    var digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.startsWith('60')) digits = '0${digits.substring(2)}';
    return digits;
  }

  static bool samePhone(String a, String b) =>
      normalizePhone(a) == normalizePhone(b);
}
// END OF FILE

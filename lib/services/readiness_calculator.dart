// Readiness score rules, shared by the admin panel.
// Same rules as the Readiness screen:
//   - 20 points for each of the 5 checklist items (max 100)
//   - minus 10 points if the household has more than 4 people
//     and water or food is missing
//   - Ready >= 80, Moderate >= 40, otherwise Critical
class ReadinessCalculator {
  static double score({
    required bool water,
    required bool food,
    required bool firstAid,
    required bool powerbank,
    required bool docs,
    required int householdSize,
  }) {
    final checked =
        [water, food, firstAid, powerbank, docs].where((item) => item).length;
    double result = checked * 20.0;
    if (householdSize > 4 && (!water || !food)) {
      result = (result - 10).clamp(0.0, 100.0).toDouble();
    }
    return result;
  }

  static String tierFor(double score) {
    if (score >= 80) return 'Ready';
    if (score >= 40) return 'Moderate';
    return 'Critical';
  }
}
// END OF FILE
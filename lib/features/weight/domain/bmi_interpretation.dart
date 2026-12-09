/// Adult-only screening categories. These values do not diagnose health.
enum AdultBmiCategory { underweight, healthyWeight, overweight, obesity }

/// A missing/invalid birth date is unknown, never an adult assumption.
enum BmiAgeEligibility { adult, under18, unknown }

const adultBmiAgeYears = 18;

BmiAgeEligibility bmiAgeEligibility(DateTime? dateOfBirth, {DateTime? today}) {
  if (dateOfBirth == null) return BmiAgeEligibility.unknown;
  final current = today ?? DateTime.now();
  final currentDay = DateTime.utc(current.year, current.month, current.day);
  final birthDay = DateTime.utc(
    dateOfBirth.year,
    dateOfBirth.month,
    dateOfBirth.day,
  );
  if (birthDay.isAfter(currentDay)) return BmiAgeEligibility.unknown;

  var age = currentDay.year - birthDay.year;
  final birthdayHasPassed =
      (currentDay.month > birthDay.month) ||
      (currentDay.month == birthDay.month && currentDay.day >= birthDay.day);
  if (!birthdayHasPassed) age--;
  return age >= adultBmiAgeYears
      ? BmiAgeEligibility.adult
      : BmiAgeEligibility.under18;
}

AdultBmiCategory? adultBmiCategory(double bmi) {
  if (!bmi.isFinite || bmi <= 0) return null;
  if (bmi < 18.5) return AdultBmiCategory.underweight;
  if (bmi < 25) return AdultBmiCategory.healthyWeight;
  if (bmi < 30) return AdultBmiCategory.overweight;
  return AdultBmiCategory.obesity;
}

String adultBmiCategoryLabel(AdultBmiCategory category) => switch (category) {
  AdultBmiCategory.underweight => 'Underweight',
  AdultBmiCategory.healthyWeight => 'Healthy weight',
  AdultBmiCategory.overweight => 'Overweight',
  AdultBmiCategory.obesity => 'Obesity',
};

import 'package:fittrack/features/weight/domain/bmi_interpretation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('adult BMI categories', () {
    test('uses the standard category boundaries', () {
      expect(adultBmiCategory(18.49), AdultBmiCategory.underweight);
      expect(adultBmiCategory(18.5), AdultBmiCategory.healthyWeight);
      expect(adultBmiCategory(24.99), AdultBmiCategory.healthyWeight);
      expect(adultBmiCategory(25), AdultBmiCategory.overweight);
      expect(adultBmiCategory(29.99), AdultBmiCategory.overweight);
      expect(adultBmiCategory(30), AdultBmiCategory.obesity);
    });

    test('invalid values do not receive a category', () {
      expect(adultBmiCategory(double.nan), isNull);
      expect(adultBmiCategory(double.infinity), isNull);
      expect(adultBmiCategory(0), isNull);
      expect(adultBmiCategory(-1), isNull);
    });
  });

  group('adult age eligibility', () {
    final today = DateTime(2026, 12, 9);

    test('turns adult on the eighteenth birthday, not the day before', () {
      expect(
        bmiAgeEligibility(DateTime(2008, 12, 10), today: today),
        BmiAgeEligibility.under18,
      );
      expect(
        bmiAgeEligibility(DateTime(2008, 12, 9), today: today),
        BmiAgeEligibility.adult,
      );
    });

    test('missing and future dates remain unknown', () {
      expect(bmiAgeEligibility(null, today: today), BmiAgeEligibility.unknown);
      expect(
        bmiAgeEligibility(DateTime(2027, 1, 1), today: today),
        BmiAgeEligibility.unknown,
      );
    });
  });
}

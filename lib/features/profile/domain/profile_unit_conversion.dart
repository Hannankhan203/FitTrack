const double centimetersPerInch = 2.54;
const double kilogramsPerPound = 0.45359237;

class FeetAndInches {
  const FeetAndInches({required this.feet, required this.inches});

  final int feet;
  final double inches;
}

double centimetersFromFeetAndInches(int feet, double inches) {
  if (feet < 0 || !inches.isFinite || inches < 0 || inches >= 12) {
    throw const FormatException('Enter valid feet and inches.');
  }
  final totalInches = feet * 12 + inches;
  if (totalInches <= 0) {
    throw const FormatException('Height must be above zero.');
  }
  return totalInches * centimetersPerInch;
}

FeetAndInches feetAndInchesFromCentimeters(double centimeters) {
  if (!centimeters.isFinite || centimeters <= 0) {
    throw const FormatException('Height must be above zero.');
  }
  var roundedTotalInches = (centimeters / centimetersPerInch * 10).round() / 10;
  var feet = (roundedTotalInches / 12).floor();
  var inches = roundedTotalInches - feet * 12;
  if (inches >= 12) {
    feet++;
    inches = 0;
  }
  return FeetAndInches(feet: feet, inches: inches);
}

double kilogramsFromPounds(double pounds) {
  if (!pounds.isFinite || pounds <= 0) {
    throw const FormatException('Weight must be above zero.');
  }
  return pounds * kilogramsPerPound;
}

double poundsFromKilograms(double kilograms) {
  if (!kilograms.isFinite || kilograms <= 0) {
    throw const FormatException('Weight must be above zero.');
  }
  return kilograms / kilogramsPerPound;
}

String formatProfileMeasurement(double value, {int fractionDigits = 2}) {
  final formatted = value.toStringAsFixed(fractionDigits);
  return formatted.replaceFirst(RegExp(r'\.?0+$'), '');
}

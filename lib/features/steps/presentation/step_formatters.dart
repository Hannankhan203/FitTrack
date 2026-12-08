String formatStepCount(int value) => value.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
  (match) => '${match[1]},',
);

String formatStepAverage(double value) {
  final rounded = value.roundToDouble();
  if (value == rounded) return formatStepCount(rounded.toInt());
  final parts = value.toStringAsFixed(1).split('.');
  return '${formatStepCount(int.parse(parts.first))}.${parts.last}';
}

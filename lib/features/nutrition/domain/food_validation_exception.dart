/// Sanitized validation failure that identifies a field without echoing input.
final class FoodValidationException implements Exception {
  const FoodValidationException(this.field);
  final String field;

  @override
  String toString() => 'Invalid food data: $field';
}

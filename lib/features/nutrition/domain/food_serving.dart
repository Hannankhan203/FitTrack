import 'food_validation_exception.dart';

/// A named serving whose edible weight is explicitly defined in catalog data.
final class FoodServing {
  FoodServing({
    required this.id,
    required this.label,
    required this.weightGrams,
  }) {
    if (!_idPattern.hasMatch(id)) {
      throw const FoodValidationException('serving_id');
    }
    if (label.trim().isEmpty || label.trim().length > 80) {
      throw const FoodValidationException('serving_label');
    }
    if (!weightGrams.isFinite || weightGrams <= 0 || weightGrams > 20000) {
      throw const FoodValidationException('serving_weight_grams');
    }
  }

  static final RegExp _idPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,39}$');

  final String id;
  final String label;
  final double weightGrams;

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'weight_grams': weightGrams,
  };

  factory FoodServing.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final label = json['label'];
    final weight = json['weight_grams'];
    if (id is! String || label is! String || weight is! num) {
      throw const FoodValidationException('serving');
    }
    return FoodServing(id: id, label: label, weightGrams: weight.toDouble());
  }
}

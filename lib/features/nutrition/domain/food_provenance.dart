import 'food_validation_exception.dart';

enum FoodDataQuality { reference, estimated, userProvided, unavailable }

final class FoodProvenance {
  FoodProvenance({
    required this.sourceName,
    required this.sourceReference,
    required this.quality,
    required this.notes,
  }) {
    if (sourceName.trim().isEmpty || sourceReference.trim().isEmpty) {
      throw const FoodValidationException('provenance');
    }
  }

  final String sourceName;
  final String sourceReference;
  final FoodDataQuality quality;
  final String notes;

  Map<String, Object?> toJson() => {
    'source_name': sourceName,
    'source_reference': sourceReference,
    'quality': quality.name,
    'notes': notes,
  };

  factory FoodProvenance.fromJson(Map<String, dynamic> json) {
    final name = json['source_name'];
    final reference = json['source_reference'];
    final qualityId = json['quality'];
    final notes = json['notes'];
    if (name is! String ||
        reference is! String ||
        qualityId is! String ||
        notes is! String) {
      throw const FoodValidationException('provenance');
    }
    final quality = FoodDataQuality.values.where(
      (value) => value.name == qualityId,
    );
    if (quality.isEmpty) throw const FoodValidationException('quality');
    return FoodProvenance(
      sourceName: name,
      sourceReference: reference,
      quality: quality.first,
      notes: notes,
    );
  }
}

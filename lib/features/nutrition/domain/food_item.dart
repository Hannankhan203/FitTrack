import 'food_category.dart';
import 'food_nutrition.dart';
import 'food_provenance.dart';
import 'food_serving.dart';
import 'food_validation_exception.dart';

final class FoodItem {
  FoodItem({
    required this.id,
    required this.englishName,
    this.localName,
    required this.category,
    required this.description,
    required this.nutrition,
    required List<FoodServing> servings,
    required this.isBuiltIn,
    this.ownerUserId,
    required List<String> aliases,
    required this.provenance,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : aliases = List.unmodifiable(aliases.map((alias) => alias.trim())),
       servings = List.unmodifiable(servings),
       createdAt = createdAt?.toUtc(),
       updatedAt = updatedAt?.toUtc() {
    final idValid = isBuiltIn ? _slug.hasMatch(id) : _uuid.hasMatch(id);
    if (!idValid) throw const FoodValidationException('id');
    if (englishName.trim().isEmpty || englishName.trim().length > 120) {
      throw const FoodValidationException('english_name');
    }
    if (localName != null && localName!.trim().isEmpty) {
      throw const FoodValidationException('local_name');
    }
    if (description.trim().isEmpty || description.trim().length > 600) {
      throw const FoodValidationException('description');
    }
    if (this.aliases.any((alias) => alias.isEmpty || alias.length > 80)) {
      throw const FoodValidationException('aliases');
    }
    if (this.aliases.toSet().length != this.aliases.length) {
      throw const FoodValidationException('aliases');
    }
    final servingIds = this.servings.map((serving) => serving.id).toSet();
    if (servingIds.length != this.servings.length) {
      throw const FoodValidationException('servings');
    }
    if (isBuiltIn) {
      if (ownerUserId != null) {
        throw const FoodValidationException('owner_user_id');
      }
    } else {
      if (ownerUserId == null || !_uuid.hasMatch(ownerUserId!)) {
        throw const FoodValidationException('owner_user_id');
      }
      if (createdAt == null || updatedAt == null) {
        throw const FoodValidationException('timestamps');
      }
    }
    if ((createdAt == null) != (updatedAt == null) ||
        (createdAt != null &&
            updatedAt != null &&
            updatedAt.isBefore(createdAt))) {
      throw const FoodValidationException('timestamps');
    }
    if (provenance.quality == FoodDataQuality.unavailable &&
        nutrition != null) {
      throw const FoodValidationException('provenance');
    }
    if (provenance.quality != FoodDataQuality.unavailable &&
        nutrition == null) {
      throw const FoodValidationException('nutrition');
    }
  }

  static final RegExp _slug = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
  static final RegExp _uuid = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );

  final String id;
  final String englishName;
  final String? localName;
  final FoodCategory category;
  final String description;
  final FoodNutrition? nutrition;
  final List<FoodServing> servings;
  final bool isBuiltIn;
  final String? ownerUserId;
  final List<String> aliases;
  final FoodProvenance provenance;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get name => englishName;

  Map<String, Object?> toJson() => {
    'id': id,
    'english_name': englishName,
    'local_name': localName,
    'food_category': category.id,
    'description': description,
    'nutrition_per_100g': nutrition?.toJson(),
    'servings': servings.map((serving) => serving.toJson()).toList(),
    'is_built_in': isBuiltIn,
    'owner_user_id': ownerUserId,
    'aliases': aliases,
    'provenance': provenance.toJson(),
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  factory FoodItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final englishName = json['english_name'];
    final localName = json['local_name'];
    final categoryId = json['food_category'];
    final description = json['description'];
    final builtIn = json['is_built_in'];
    final owner = json['owner_user_id'];
    final rawAliases = json['aliases'];
    final rawServings = json['servings'];
    final rawNutrition = json['nutrition_per_100g'];
    final rawProvenance = json['provenance'];
    if (id is! String ||
        englishName is! String ||
        (localName != null && localName is! String) ||
        categoryId is! String ||
        description is! String ||
        builtIn is! bool ||
        (owner != null && owner is! String) ||
        rawAliases is! List ||
        rawServings is! List ||
        (rawNutrition != null && rawNutrition is! Map) ||
        rawProvenance is! Map) {
      throw const FoodValidationException('food_item');
    }
    if (rawAliases.any((alias) => alias is! String) ||
        rawServings.any((serving) => serving is! Map)) {
      throw const FoodValidationException('food_item');
    }
    return FoodItem(
      id: id,
      englishName: englishName,
      localName: localName as String?,
      category: FoodCategory.fromId(categoryId),
      description: description,
      nutrition: rawNutrition == null
          ? null
          : FoodNutrition.fromJson(Map<String, dynamic>.from(rawNutrition)),
      servings: rawServings
          .map(
            (serving) =>
                FoodServing.fromJson(Map<String, dynamic>.from(serving as Map)),
          )
          .toList(),
      isBuiltIn: builtIn,
      ownerUserId: owner as String?,
      aliases: rawAliases.cast<String>(),
      provenance: FoodProvenance.fromJson(
        Map<String, dynamic>.from(rawProvenance),
      ),
      createdAt: _timestamp(json, 'created_at'),
      updatedAt: _timestamp(json, 'updated_at'),
    );
  }

  static DateTime? _timestamp(Map<String, dynamic> json, String field) {
    final value = json[field];
    if (value == null) return null;
    if (value is! String) throw FoodValidationException(field);
    try {
      return DateTime.parse(value).toUtc();
    } on FormatException {
      throw FoodValidationException(field);
    }
  }
}

int compareFoodItems(FoodItem a, FoodItem b) {
  final byName = a.englishName.toLowerCase().compareTo(
    b.englishName.toLowerCase(),
  );
  return byName == 0 ? a.id.compareTo(b.id) : byName;
}

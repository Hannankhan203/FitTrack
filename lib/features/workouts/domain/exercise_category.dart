/// Stable built-in exercise category metadata. Icon names are resolved by UI.
class ExerciseCategory {
  const ExerciseCategory({
    required this.id,
    required this.displayName,
    required this.iconName,
  });

  final String id;
  final String displayName;
  final String iconName;

  Map<String, Object?> toJson() => {
    'id': id,
    'display_name': displayName,
    'icon_name': iconName,
  };

  factory ExerciseCategory.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final displayName = json['display_name'];
    final iconName = json['icon_name'];
    if (id is! String || !_stableId.hasMatch(id)) {
      throw const FormatException('Invalid exercise category identifier.');
    }
    if (displayName is! String || displayName.trim().isEmpty) {
      throw const FormatException('Invalid exercise category name.');
    }
    if (iconName is! String || iconName.trim().isEmpty) {
      throw const FormatException('Invalid exercise category icon.');
    }
    return ExerciseCategory(
      id: id,
      displayName: displayName.trim(),
      iconName: iconName.trim(),
    );
  }
}

final RegExp _stableId = RegExp(r'^[a-z0-9]+(?:_[a-z0-9]+)*$');

import 'dart:math';

import '../domain/custom_food_repository.dart';
import '../domain/food_item.dart';
import '../domain/food_nutrition.dart';
import '../domain/food_provenance.dart';
import '../domain/food_validation_exception.dart';
import 'custom_food_gateway.dart';

class SupabaseCustomFoodRepository implements CustomFoodRepository {
  SupabaseCustomFoodRepository(this._gateway);
  final CustomFoodGateway _gateway;
  List<FoodItem>? _ownedCache;
  String? _cacheOwner;
  DateTime? _cacheLoadedAt;
  static const _cacheLifetime = Duration(seconds: 30);
  static const _pageSize = 100;
  static const _maxCachedFoods = 10000;
  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
  );
  @override
  String? get authenticatedUserId =>
      _uuidPattern.hasMatch(_gateway.authenticatedUserId ?? '')
      ? _gateway.authenticatedUserId
      : null;
  @override
  bool canManage(FoodItem food) =>
      !food.isBuiltIn && _sameUuid(food.ownerUserId, authenticatedUserId);

  @override
  Future<CustomFoodResult<List<FoodItem>>> searchCustom({
    String query = '',
  }) async {
    final owner = authenticatedUserId;
    if (owner == null) return _failure(CustomFoodFailureKind.unauthenticated);
    try {
      final rows = await _loadOwned(owner);
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(CustomFoodFailureKind.ownershipMismatch);
      }
      if (rows == null) {
        return _failure(CustomFoodFailureKind.unavailable);
      }
      final foods = rows.where((food) {
        final term = query.trim().toLowerCase();
        return term.isEmpty ||
            [
              food.englishName,
              food.localName ?? '',
              ...food.aliases,
            ].any((value) => value.toLowerCase().contains(term));
      }).toList()..sort(compareFoodItems);
      return CustomFoodSuccess(List.unmodifiable(foods));
    } on CustomFoodGatewayException catch (error) {
      return _failure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? error.kind
            : CustomFoodFailureKind.ownershipMismatch,
      );
    } on FoodValidationException {
      return _failure(CustomFoodFailureKind.invalidData);
    } on FormatException {
      return _failure(CustomFoodFailureKind.invalidData);
    } on ArgumentError {
      return _failure(CustomFoodFailureKind.invalidData);
    } on Object {
      return _failure(CustomFoodFailureKind.unexpected);
    }
  }

  @override
  Future<CustomFoodResult<FoodItem?>> getCustomById(String id) async {
    final result = await searchCustom();
    if (result case CustomFoodFailure<List<FoodItem>>(:final kind)) {
      return _failure(kind);
    }
    final foods = (result as CustomFoodSuccess<List<FoodItem>>).value;
    return CustomFoodSuccess(foods.where((food) => food.id == id).firstOrNull);
  }

  @override
  Future<CustomFoodResult<FoodItem>> createCustom(CustomFoodDraft draft) async {
    final owner = authenticatedUserId;
    if (owner == null) return _failure(CustomFoodFailureKind.unauthenticated);
    final now = DateTime.now().toUtc();
    final id = _newUuid();
    try {
      final food = _makeFood(id, owner, draft, now, now);
      final row = await _gateway.insertOwned(owner, _toRow(food));
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(CustomFoodFailureKind.ownershipMismatch);
      }
      _invalidateCache();
      return CustomFoodSuccess(_decode(row, owner));
    } on FoodValidationException {
      return _failure(CustomFoodFailureKind.invalidData);
    } on FormatException {
      return _failure(CustomFoodFailureKind.invalidData);
    } on ArgumentError {
      return _failure(CustomFoodFailureKind.invalidData);
    } on CustomFoodGatewayException catch (error) {
      return _failure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? error.kind
            : CustomFoodFailureKind.ownershipMismatch,
      );
    } on Object {
      return _failure(CustomFoodFailureKind.unexpected);
    }
  }

  @override
  Future<CustomFoodResult<FoodItem>> updateCustom(
    FoodItem food,
    CustomFoodDraft draft, {
    DateTime? expectedUpdatedAt,
  }) async {
    final owner = authenticatedUserId;
    if (owner == null) return _failure(CustomFoodFailureKind.unauthenticated);
    if (!canManage(food) || !_uuidPattern.hasMatch(food.id)) {
      return _failure(CustomFoodFailureKind.ownershipMismatch);
    }
    try {
      final updated = _makeFood(
        food.id,
        owner,
        draft,
        food.createdAt!,
        DateTime.now().toUtc(),
      );
      final row = await _gateway.updateOwned(
        owner,
        food.id,
        _toRow(updated),
        expectedUpdatedAt: expectedUpdatedAt ?? food.updatedAt,
      );
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(CustomFoodFailureKind.ownershipMismatch);
      }
      _invalidateCache();
      return row == null
          ? _failure(CustomFoodFailureKind.conflict)
          : CustomFoodSuccess(_decode(row, owner));
    } on FoodValidationException {
      return _failure(CustomFoodFailureKind.invalidData);
    } on FormatException {
      return _failure(CustomFoodFailureKind.invalidData);
    } on ArgumentError {
      return _failure(CustomFoodFailureKind.invalidData);
    } on CustomFoodGatewayException catch (error) {
      return _failure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? error.kind
            : CustomFoodFailureKind.ownershipMismatch,
      );
    } on Object {
      return _failure(CustomFoodFailureKind.unexpected);
    }
  }

  @override
  Future<CustomFoodResult<void>> deleteCustom(
    String id, {
    DateTime? expectedUpdatedAt,
  }) async {
    final owner = authenticatedUserId;
    if (owner == null) return _failure(CustomFoodFailureKind.unauthenticated);
    if (!_uuidPattern.hasMatch(id)) {
      return _failure(CustomFoodFailureKind.invalidData);
    }
    try {
      final deleted = await _gateway.deleteOwned(
        owner,
        id,
        expectedUpdatedAt: expectedUpdatedAt,
      );
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) {
        return _failure(CustomFoodFailureKind.ownershipMismatch);
      }
      if (deleted) _invalidateCache();
      return deleted
          ? const CustomFoodSuccess(null)
          : _failure(
              expectedUpdatedAt == null
                  ? CustomFoodFailureKind.notFound
                  : CustomFoodFailureKind.conflict,
            );
    } on CustomFoodGatewayException catch (error) {
      return _failure(
        _sameUuid(_gateway.authenticatedUserId, owner)
            ? error.kind
            : CustomFoodFailureKind.ownershipMismatch,
      );
    } on Object {
      return _failure(CustomFoodFailureKind.unexpected);
    }
  }

  Future<List<FoodItem>?> _loadOwned(String owner) async {
    final now = DateTime.now().toUtc();
    final cached = _ownedCache;
    final loadedAt = _cacheLoadedAt;
    if (_sameUuid(_cacheOwner, owner) &&
        cached != null &&
        loadedAt != null &&
        now.difference(loadedAt) <= _cacheLifetime) {
      return cached;
    }

    final foods = <FoodItem>[];
    for (var offset = 0; offset <= _maxCachedFoods; offset += _pageSize) {
      final rows = await _gateway.selectOwnedPage(
        owner,
        offset: offset,
        limit: _pageSize,
      );
      if (!_sameUuid(_gateway.authenticatedUserId, owner)) return null;
      foods.addAll(rows.map((row) => _decode(row, owner)));
      if (rows.length < _pageSize) {
        foods.sort(compareFoodItems);
        final result = List<FoodItem>.unmodifiable(foods);
        _ownedCache = result;
        _cacheOwner = owner;
        _cacheLoadedAt = DateTime.now().toUtc();
        return result;
      }
      if (foods.length >= _maxCachedFoods) {
        final extra = await _gateway.selectOwnedPage(
          owner,
          offset: offset + _pageSize,
          limit: 1,
        );
        if (!_sameUuid(_gateway.authenticatedUserId, owner)) return null;
        if (extra.isNotEmpty) return null;
        foods.sort(compareFoodItems);
        final result = List<FoodItem>.unmodifiable(foods);
        _ownedCache = result;
        _cacheOwner = owner;
        _cacheLoadedAt = DateTime.now().toUtc();
        return result;
      }
    }
    return null;
  }

  void _invalidateCache() {
    _ownedCache = null;
    _cacheOwner = null;
    _cacheLoadedAt = null;
  }

  FoodItem _decode(CustomFoodRow row, String owner) {
    final aliases = row['aliases'];
    final servings = row['servings'];
    if (!_sameUuid(row['owner_user_id'], owner) ||
        row['is_built_in'] != false ||
        aliases is! List ||
        servings is! List) {
      throw const FoodValidationException('ownership');
    }
    final sourceName = row['source_name'];
    final sourceReference = row['source_reference'];
    final provenanceNotes = row['provenance_notes'];
    if (sourceName is! String ||
        sourceReference is! String ||
        provenanceNotes is! String) {
      throw const FoodValidationException('provenance');
    }
    try {
      return FoodItem.fromJson({
        'id': row['food_id'],
        'english_name': row['english_name'],
        'local_name': row['local_name'],
        'food_category': row['category'],
        'description': row['description'],
        'is_built_in': false,
        'owner_user_id': owner,
        'aliases': aliases,
        'servings': servings,
        'nutrition_per_100g': FoodNutrition(
          caloriesKcal: _num(row['calories_kcal']),
          proteinG: _num(row['protein_g']),
          carbohydratesG: _num(row['carbohydrates_g']),
          fatG: _num(row['fat_g']),
          fiberG: _nullableNum(row['fiber_g']),
          sugarG: _nullableNum(row['sugar_g']),
          saturatedFatG: _nullableNum(row['saturated_fat_g']),
        ).toJson(),
        'provenance': FoodProvenance(
          sourceName: sourceName,
          sourceReference: sourceReference,
          quality: FoodDataQuality.userProvided,
          notes: provenanceNotes,
        ).toJson(),
        'created_at': row['created_at'],
        'updated_at': row['updated_at'],
      });
    } on TypeError {
      throw const FoodValidationException('food_item');
    }
  }

  FoodItem _makeFood(
    String id,
    String owner,
    CustomFoodDraft draft,
    DateTime created,
    DateTime updated,
  ) => FoodItem(
    id: id,
    englishName: draft.name.trim(),
    localName: draft.localName?.trim().isEmpty == true
        ? null
        : draft.localName?.trim(),
    category: draft.category,
    description: draft.description.trim().isEmpty
        ? 'Custom food added by you.'
        : draft.description.trim(),
    nutrition: draft.nutrition,
    servings: draft.servings,
    isBuiltIn: false,
    ownerUserId: owner,
    aliases: draft.aliases,
    provenance: FoodProvenance(
      sourceName: 'User provided',
      sourceReference: 'Custom food entry',
      quality: FoodDataQuality.userProvided,
      notes: 'Nutrition values were entered by the user and have not been independently verified.',
    ),
    createdAt: created,
    updatedAt: updated,
  );
  CustomFoodRow _toRow(FoodItem food) => {
    'food_id': food.id,
    'english_name': food.englishName,
    'local_name': food.localName,
    'category': food.category.id,
    'description': food.description,
    'aliases': food.aliases,
    'calories_kcal': food.nutrition!.caloriesKcal,
    'protein_g': food.nutrition!.proteinG,
    'carbohydrates_g': food.nutrition!.carbohydratesG,
    'fat_g': food.nutrition!.fatG,
    'fiber_g': food.nutrition!.fiberG,
    'sugar_g': food.nutrition!.sugarG,
    'saturated_fat_g': food.nutrition!.saturatedFatG,
    'servings': food.servings.map((item) => item.toJson()).toList(),
    'source_name': 'User provided',
    'source_reference': 'Custom food entry',
    'data_quality': 'userProvided',
    'provenance_notes': food.provenance.notes,
  };
  double _num(Object? value) {
    if (value is num && value.isFinite) return value.toDouble();
    throw const FoodValidationException('nutrient');
  }

  double? _nullableNum(Object? value) => value == null ? null : _num(value);
  String _newUuid() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  bool _sameUuid(Object? left, String? right) =>
      left is String &&
      right != null &&
      left.toLowerCase() == right.toLowerCase();

  CustomFoodFailure<T> _failure<T>(CustomFoodFailureKind kind) =>
      CustomFoodFailure(kind);
}

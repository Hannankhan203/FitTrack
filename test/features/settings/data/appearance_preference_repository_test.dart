import 'package:flutter_test/flutter_test.dart';
import 'package:fittrack/features/settings/data/appearance_preference_repository.dart';
import 'package:fittrack/features/settings/domain/appearance_preference.dart';
import 'package:fittrack/features/settings/domain/appearance_preference_repository.dart';

void main() {
  test('missing preference returns null without writing a default', () async {
    final store = _FakeStore();
    final repository = LocalAppearancePreferenceRepository(store);

    expect(await repository.load(), isNull);
    expect(store.writes, isEmpty);
  });

  test('explicit choices persist and restore using a stable key', () async {
    final store = _FakeStore();
    final repository = LocalAppearancePreferenceRepository(store);

    await repository.save(AppearancePreference.dark);

    expect(store.values, {'fittrack.appearance': 'dark'});
    expect(await repository.load(), AppearancePreference.dark);
  });

  test('invalid stored strings safely behave as an unset value', () async {
    final store = _FakeStore()..values['fittrack.appearance'] = 'unknown';
    final repository = LocalAppearancePreferenceRepository(store);

    expect(await repository.load(), isNull);
    expect(store.writes, isEmpty);
  });

  test('load and save failures are typed and do not leak raw errors', () async {
    final store = _FakeStore()
      ..readError = Exception('private platform detail');
    final repository = LocalAppearancePreferenceRepository(store);

    await expectLater(
      repository.load(),
      throwsA(isA<AppearancePreferenceStorageException>()),
    );
    store
      ..readError = null
      ..writeResult = false;
    await expectLater(
      repository.save(AppearancePreference.light),
      throwsA(isA<AppearancePreferenceStorageException>()),
    );
    store.writeError = Exception('private platform detail');
    try {
      await repository.save(AppearancePreference.dark);
      fail('Expected a sanitized storage error.');
    } on AppearancePreferenceStorageException catch (error) {
      expect(error.toString(), isNot(contains('private platform detail')));
      expect(error.userMessage, isNot(contains('private platform detail')));
    }
  });
}

class _FakeStore implements AppearancePreferenceStore {
  final Map<String, String> values = {};
  final List<String> writes = [];
  Object? readError;
  Object? writeError;
  bool writeResult = true;

  @override
  Future<String?> readString(String key) async {
    if (readError case final error?) throw error;
    return values[key];
  }

  @override
  Future<bool> writeString(String key, String value) async {
    writes.add('$key=$value');
    if (writeError case final error?) throw error;
    if (writeResult) values[key] = value;
    return writeResult;
  }
}

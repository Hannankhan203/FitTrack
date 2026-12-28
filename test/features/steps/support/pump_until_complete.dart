import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Drives [future] to completion inside a `testWidgets` `FakeAsync` zone by
/// calling `tester.pump()` until completion instead of awaiting an unpumped
/// microtask-backed [Future].
///
/// Preserves original asynchronous errors and stack traces, and fails loudly
/// with a diagnostic message if [maxPumps] is exceeded.
Future<T> pumpUntilComplete<T>(
  WidgetTester tester,
  Future<T> future, {
  String description = 'async operation',
  int maxPumps = 64,
}) async {
  var completed = false;
  T? result;
  Object? caughtError;
  StackTrace? caughtStackTrace;

  unawaited(
    future.then<void>(
      (value) {
        result = value;
        completed = true;
      },
      onError: (Object error, StackTrace stackTrace) {
        caughtError = error;
        caughtStackTrace = stackTrace;
        completed = true;
      },
    ),
  );

  for (var i = 0; i < maxPumps && !completed; i++) {
    await tester.pump();
  }

  if (!completed) {
    fail(
      'Timed out after $maxPumps tester.pump() cycles waiting for $description.',
    );
  }
  if (caughtError != null) {
    Error.throwWithStackTrace(caughtError!, caughtStackTrace!);
  }
  return result as T;
}

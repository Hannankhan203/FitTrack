import 'package:flutter/material.dart';

import '../domain/exercise_repository.dart' as exercise_repository;
import '../domain/workout_models.dart';
import '../domain/workout_repositories.dart';
import 'active_workout_page.dart';
import 'exercise_repository_scope.dart';
import 'workout_repository_scope.dart';

Future<void> startOrResumeWorkout(
  BuildContext context, {
  WorkoutTemplate? template,
}) async {
  final repositories = WorkoutRepositoryScope.maybeOf(context);
  final sessions = repositories?.sessions;
  final sets = repositories?.sets;
  final exercises = ExerciseRepositoryScope.maybeOf(context);
  if (sessions == null || sets == null || exercises == null) {
    _message(
      context,
      'Workout logging is unavailable until Supabase is configured.',
    );
    return;
  }
  final active = await sessions.activeSession();
  if (!context.mounted) return;
  switch (active) {
    case WorkoutFailure<WorkoutSession?>(:final kind):
      _message(context, _failureMessage(kind));
      return;
    case WorkoutSuccess<WorkoutSession?>(:final value) when value != null:
      final resume = await _confirmResume(context, value);
      if (resume != true || !context.mounted) return;
      await _openWorkout(context, value, sessions, sets, exercises);
      return;
    case WorkoutSuccess<WorkoutSession?>():
      break;
  }

  final result = await sessions.startSession(templateId: template?.id);
  if (!context.mounted) return;
  switch (result) {
    case WorkoutSuccess<WorkoutSession>(:final value):
      await _openWorkout(context, value, sessions, sets, exercises);
    case WorkoutFailure<WorkoutSession>(kind: WorkoutFailureKind.conflict):
      final retry = await sessions.activeSession();
      if (!context.mounted) return;
      if (retry case WorkoutSuccess<WorkoutSession?>(:final value?)) {
        if (await _confirmResume(context, value) == true && context.mounted) {
          await _openWorkout(context, value, sessions, sets, exercises);
        }
      } else if (retry case WorkoutFailure<WorkoutSession?>(:final kind)) {
        _message(context, _failureMessage(kind));
      } else {
        _message(
          context,
          'An active workout already exists. Refresh and try again.',
        );
      }
    case WorkoutFailure<WorkoutSession>(:final kind):
      _message(context, _failureMessage(kind));
  }
}

Future<bool?> _confirmResume(BuildContext context, WorkoutSession session) =>
    showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Workout in progress'),
        content: Text('“${session.name}” is already active. Resume it?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Resume'),
          ),
        ],
      ),
    );

Future<void> _openWorkout(
  BuildContext context,
  WorkoutSession session,
  WorkoutSessionRepository sessions,
  WorkoutSetRepository sets,
  exercise_repository.ExerciseRepository exercises,
) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => ActiveWorkoutPage(
        session: session,
        sessionRepository: sessions,
        setRepository: sets,
        exerciseRepository: exercises,
      ),
    ),
  );
}

void _message(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

String _failureMessage(WorkoutFailureKind kind) => switch (kind) {
  WorkoutFailureKind.unauthenticated => 'Sign in again to manage workouts.',
  WorkoutFailureKind.permissionDenied || WorkoutFailureKind.ownershipMismatch =>
    'This workout is not available for the current account.',
  WorkoutFailureKind.notFound || WorkoutFailureKind.referenceConflict =>
    'The selected workout is no longer available.',
  WorkoutFailureKind.invalidData => 'Check the workout details and try again.',
  WorkoutFailureKind.conflict => 'Another workout is already in progress.',
  WorkoutFailureKind.unavailable || WorkoutFailureKind.unexpected =>
    'Workout service is temporarily unavailable. Please retry.',
};

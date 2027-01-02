import 'package:flutter/widgets.dart';

import '../data/local_custom_exercise_media_store.dart';
import 'custom_exercise_video_picker.dart';
import 'exercise_video_player.dart';

/// Optional dependency scope providing device-local custom exercise media
/// storage, video picking, and playback backends to Workouts pages and tests.
///
/// When omitted (such as in pre-existing widget tests), consumers fall back to
/// safe defaults so existing call sites continue working unchanged.
class ExerciseMediaScope extends InheritedWidget {
  const ExerciseMediaScope({
    required this.mediaStore,
    this.videoPicker,
    this.videoPlayerBackend,
    this.activeUserIdProvider,
    this.isOffline = false,
    required super.child,
    super.key,
  });

  final LocalCustomExerciseMediaStore mediaStore;
  final CustomExerciseVideoPicker? videoPicker;
  final ExerciseVideoPlayerBackend? videoPlayerBackend;
  final String? Function()? activeUserIdProvider;
  final bool isOffline;

  static ExerciseMediaScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ExerciseMediaScope>();

  @override
  bool updateShouldNotify(ExerciseMediaScope oldWidget) =>
      mediaStore != oldWidget.mediaStore ||
      videoPicker != oldWidget.videoPicker ||
      videoPlayerBackend != oldWidget.videoPlayerBackend ||
      activeUserIdProvider != oldWidget.activeUserIdProvider ||
      isOffline != oldWidget.isOffline;
}

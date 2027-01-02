import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

/// Result of attempting to pick a local demonstration video from the device.
sealed class CustomExerciseVideoPickResult {
  const CustomExerciseVideoPickResult();
}

final class CustomExerciseVideoPicked extends CustomExerciseVideoPickResult {
  const CustomExerciseVideoPicked(this.video);

  final PickedCustomExerciseVideo video;
}

final class CustomExerciseVideoPickCancelled
    extends CustomExerciseVideoPickResult {
  const CustomExerciseVideoPickCancelled();
}

final class CustomExerciseVideoPickDenied
    extends CustomExerciseVideoPickResult {
  const CustomExerciseVideoPickDenied({this.permanentlyDenied = false});

  final bool permanentlyDenied;
}

final class CustomExerciseVideoPickUnavailable
    extends CustomExerciseVideoPickResult {
  const CustomExerciseVideoPickUnavailable();
}

/// Abstract representation of a selected video file (mirrors [ProgressPhotoImage]
/// so validation and import can be tested deterministically without OS pickers).
abstract interface class PickedCustomExerciseVideo {
  String get name;

  String get path;

  Future<int> length();

  Future<Uint8List> readHeaderBytes({int maxBytes = 64});

  Future<Uint8List> readAsBytes();
}

abstract interface class CustomExerciseVideoPicker {
  Future<CustomExerciseVideoPickResult> pickFromGallery();
}

/// Reuses the existing `image_picker` dependency (`pickVideo`) so no extra
/// file-picker package is needed.
class DeviceCustomExerciseVideoPicker implements CustomExerciseVideoPicker {
  DeviceCustomExerciseVideoPicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<CustomExerciseVideoPickResult> pickFromGallery() async {
    try {
      final file = await _picker.pickVideo(source: ImageSource.gallery);
      return file == null
          ? const CustomExerciseVideoPickCancelled()
          : CustomExerciseVideoPicked(_XFilePickedVideo(file));
    } on PlatformException catch (error) {
      final code = error.code.toLowerCase();
      if (code.contains('permission') || code.contains('access_denied')) {
        return const CustomExerciseVideoPickDenied(permanentlyDenied: true);
      }
      return const CustomExerciseVideoPickUnavailable();
    } on Object {
      return const CustomExerciseVideoPickUnavailable();
    }
  }
}

class _XFilePickedVideo implements PickedCustomExerciseVideo {
  const _XFilePickedVideo(this.file);

  final XFile file;

  @override
  String get name => file.name;

  @override
  String get path => file.path;

  @override
  Future<int> length() => file.length();

  @override
  Future<Uint8List> readHeaderBytes({int maxBytes = 64}) async {
    final total = await file.length();
    if (total <= 0) return Uint8List(0);
    final end = math.min(total, maxBytes);
    final chunks = <int>[];
    await for (final chunk in file.openRead(0, end)) {
      chunks.addAll(chunk);
      if (chunks.length >= end) break;
    }
    return Uint8List.fromList(
      chunks.length > end ? chunks.sublist(0, end) : chunks,
    );
  }

  @override
  Future<Uint8List> readAsBytes() => file.readAsBytes();
}

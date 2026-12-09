import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

sealed class ProgressPhotoPickResult {
  const ProgressPhotoPickResult();
}

final class ProgressPhotoPicked extends ProgressPhotoPickResult {
  const ProgressPhotoPicked(this.image);
  final ProgressPhotoImage image;
}

final class ProgressPhotoPickCancelled extends ProgressPhotoPickResult {
  const ProgressPhotoPickCancelled();
}

final class ProgressPhotoPickDenied extends ProgressPhotoPickResult {
  const ProgressPhotoPickDenied({this.permanentlyDenied = false});
  final bool permanentlyDenied;
}

final class ProgressPhotoPickUnavailable extends ProgressPhotoPickResult {
  const ProgressPhotoPickUnavailable();
}

abstract interface class ProgressPhotoImage {
  String get name;
  String get path;
  Future<int> length();
  Future<Uint8List> readAsBytes();
}

abstract interface class ProgressPhotoPicker {
  Future<ProgressPhotoPickResult> pickFromGallery();
}

class DeviceProgressPhotoPicker implements ProgressPhotoPicker {
  DeviceProgressPhotoPicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();
  final ImagePicker _picker;

  @override
  Future<ProgressPhotoPickResult> pickFromGallery() async {
    try {
      final file = await _picker.pickImage(source: ImageSource.gallery);
      return file == null
          ? const ProgressPhotoPickCancelled()
          : ProgressPhotoPicked(_XFilePhotoImage(file));
    } on PlatformException catch (error) {
      if (error.code.toLowerCase().contains('permission') ||
          error.code.toLowerCase().contains('access_denied')) {
        return const ProgressPhotoPickDenied(permanentlyDenied: true);
      }
      return const ProgressPhotoPickUnavailable();
    } on Exception {
      return const ProgressPhotoPickUnavailable();
    }
  }
}

class _XFilePhotoImage implements ProgressPhotoImage {
  const _XFilePhotoImage(this.file);
  final XFile file;
  @override
  String get name => file.name;
  @override
  String get path => file.path;
  @override
  Future<int> length() => file.length();
  @override
  Future<Uint8List> readAsBytes() => file.readAsBytes();
}

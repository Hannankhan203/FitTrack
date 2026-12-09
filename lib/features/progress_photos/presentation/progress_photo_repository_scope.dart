import 'package:flutter/widgets.dart';

import '../domain/progress_photo_repository.dart';

class ProgressPhotoRepositoryScope extends InheritedWidget {
  const ProgressPhotoRepositoryScope({
    required this.repositories,
    required super.child,
    super.key,
  });

  final ProgressPhotoRepositories? repositories;

  static ProgressPhotoRepositories? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ProgressPhotoRepositoryScope>()
      ?.repositories;

  @override
  bool updateShouldNotify(ProgressPhotoRepositoryScope oldWidget) =>
      !identical(repositories, oldWidget.repositories);
}

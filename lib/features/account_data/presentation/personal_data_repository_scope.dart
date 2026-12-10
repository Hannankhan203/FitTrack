import 'package:flutter/widgets.dart';

import '../domain/account_data_repository.dart';

class PersonalDataRepositoryScope extends InheritedWidget {
  const PersonalDataRepositoryScope({
    required this.repository,
    required super.child,
    super.key,
  });
  final PersonalDataRepository? repository;

  static PersonalDataRepository? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PersonalDataRepositoryScope>()
      ?.repository;

  @override
  bool updateShouldNotify(PersonalDataRepositoryScope oldWidget) =>
      !identical(repository, oldWidget.repository);
}

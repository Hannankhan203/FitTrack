/// Shared password policy for registration and both password update flows.
String? validatePasswordPolicy(
  String? value, {
  String emptyMessage = 'Enter a new password.',
}) {
  final password = value ?? '';
  if (password.isEmpty) return emptyMessage;
  if (password.length < 8) return 'Use at least 8 characters.';
  if (!RegExp(r'[A-Za-z]').hasMatch(password) ||
      !RegExp(r'[0-9]').hasMatch(password)) {
    return 'Include at least one letter and one number.';
  }
  return null;
}

String? validateNewPassword(String? value) => validatePasswordPolicy(value);

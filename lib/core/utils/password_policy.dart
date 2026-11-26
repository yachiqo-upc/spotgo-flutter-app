String? passwordPolicyError(String value) {
  if (value.length < 8) return 'Use at least 8 characters.';
  if (!RegExp(r'[A-Z]').hasMatch(value)) return 'Add an uppercase letter.';
  if (!RegExp(r'[a-z]').hasMatch(value)) return 'Add a lowercase letter.';
  if (!RegExp(r'[0-9]').hasMatch(value)) return 'Add a number.';
  if (!RegExp(r'[^A-Za-z0-9]').hasMatch(value)) return 'Add a symbol.';
  return null;
}

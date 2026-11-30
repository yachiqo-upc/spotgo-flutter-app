/// Mirrors the backend password policy
/// (`iam/application/PasswordPolicy.java`) so the same message is shown
/// whether it is validated in the app or rejected by the API.
abstract final class PasswordPolicy {
  /// Returns `null` when [password] is valid, or the message that describes
  /// the first rule it breaks.
  static String? errorOf(String password) {
    if (password.length < 8) {
      return 'Password must contain at least 8 characters';
    }
    if (!password.contains(RegExp('[A-Z]'))) {
      return 'Password must contain at least one uppercase letter';
    }
    if (!password.contains(RegExp('[a-z]'))) {
      return 'Password must contain at least one lowercase letter';
    }
    if (!password.contains(RegExp('[0-9]'))) {
      return 'Password must contain at least one number';
    }
    if (!password.contains(RegExp('[^A-Za-z0-9]'))) {
      return 'Password must contain at least one symbol';
    }
    return null;
  }
}

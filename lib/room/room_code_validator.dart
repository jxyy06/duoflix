/// The result of validating a room code string.
///
/// Use pattern matching or [isValid] / [errorMessage] to inspect the outcome:
/// ```dart
/// final result = RoomCodeValidator().validate(input);
/// if (result.isValid) {
///   // proceed with network call
/// } else {
///   // show result.errorMessage in the UI
/// }
/// ```
sealed class RoomCodeValidationResult {
  const RoomCodeValidationResult();

  /// Whether the room code passed validation.
  bool get isValid;

  /// Human-readable error message for the UI, or `null` when [isValid] is
  /// `true`.
  String? get errorMessage;
}

/// The room code is correctly formatted.
final class RoomCodeValid extends RoomCodeValidationResult {
  const RoomCodeValid();

  @override
  bool get isValid => true;

  @override
  String? get errorMessage => null;
}

/// The room code is malformed; [errorMessage] describes the problem.
final class RoomCodeInvalid extends RoomCodeValidationResult {
  const RoomCodeInvalid(this.errorMessage);

  @override
  bool get isValid => false;

  @override
  final String errorMessage;
}

/// Pure, local validator for room code strings.
///
/// A valid room code is **exactly 6 characters** and contains only
/// characters from `[A-Z0-9]`.  This check is performed entirely in
/// memory — no database query is ever made.
class RoomCodeValidator {
  static const _validPattern = r'^[A-Z0-9]{6}$';
  static final _regex = RegExp(_validPattern);

  /// Validates [code] against the Room_Code format rules.
  ///
  /// Returns [RoomCodeValid] on success or [RoomCodeInvalid] with a
  /// descriptive [RoomCodeInvalid.errorMessage] on failure.
  RoomCodeValidationResult validate(String code) {
    if (code.length != 6) {
      return const RoomCodeInvalid('Invalid room code format');
    }
    if (!_regex.hasMatch(code)) {
      return const RoomCodeInvalid('Invalid room code format');
    }
    return const RoomCodeValid();
  }
}

import 'dart:math';

/// Thrown by [RoomCodeGenerator.generate] when every generated code collides
/// with an existing one and the retry limit is reached.
class RoomCodeExhaustedException implements Exception {
  const RoomCodeExhaustedException({required this.maxRetries});

  final int maxRetries;

  @override
  String toString() =>
      'RoomCodeExhaustedException: failed to generate a unique room code '
      'after $maxRetries attempt(s).';
}

/// Generates random 6-character alphanumeric room codes (`[A-Z0-9]`).
///
/// Example usage:
/// ```dart
/// final generator = RoomCodeGenerator();
/// final code = generator.generate(existing: {'ABC123', 'XYZ789'});
/// ```
class RoomCodeGenerator {
  RoomCodeGenerator({Random? random}) : _random = random ?? Random.secure();

  static const _chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  static const _codeLength = 6;

  final Random _random;

  /// Generates a unique 6-character room code not present in [existing].
  ///
  /// Retries up to [maxRetries] times (default 5) when a collision occurs.
  /// Throws [RoomCodeExhaustedException] if every attempt collides.
  String generate({
    Set<String> existing = const {},
    int maxRetries = 5,
  }) {
    for (var attempt = 0; attempt < maxRetries; attempt++) {
      final code = _randomCode();
      if (!existing.contains(code)) {
        return code;
      }
    }
    throw RoomCodeExhaustedException(maxRetries: maxRetries);
  }

  /// Generates a single random 6-character `[A-Z0-9]` string.
  String _randomCode() {
    return List.generate(
      _codeLength,
      (_) => _chars[_random.nextInt(_chars.length)],
    ).join();
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:duoflix/room/room_code_validator.dart';

void main() {
  group('RoomCodeValidator Unit Tests', () {
    late RoomCodeValidator validator;

    setUp(() {
      validator = RoomCodeValidator();
    });

    test('validate() accepts 6 character uppercase alphanumeric', () {
      final result = validator.validate('ABC123');
      expect(result.isValid, isTrue);
      expect(result.errorMessage, isNull);
    });

    test('validate() rejects empty string', () {
      final result = validator.validate('');
      expect(result.isValid, isFalse);
      expect(result.errorMessage, 'Invalid room code format');
    });

    test('validate() rejects wrong length', () {
      final result1 = validator.validate('A1');
      expect(result1.isValid, isFalse);

      final result2 = validator.validate('ABCDEF1');
      expect(result2.isValid, isFalse);
    });

    test('validate() rejects non-alphanumeric characters', () {
      final result = validator.validate('ABC-12');
      expect(result.isValid, isFalse);
    });

    test('validate() rejects lowercase characters', () {
      final result = validator.validate('abc123');
      expect(result.isValid, isFalse);
    });
  });
}

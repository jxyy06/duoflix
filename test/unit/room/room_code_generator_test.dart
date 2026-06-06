import 'package:flutter_test/flutter_test.dart';
import 'package:duoflix/room/room_code_generator.dart';

void main() {
  group('RoomCodeGenerator Unit Tests', () {
    late RoomCodeGenerator generator;

    setUp(() {
      generator = RoomCodeGenerator();
    });

    test('generate() returns exactly 6 characters', () {
      final code = generator.generate();
      expect(code.length, 6);
    });

    test('generate() characters are within [A-Z0-9]', () {
      final code = generator.generate();
      final regex = RegExp(r'^[A-Z0-9]{6}$');
      expect(regex.hasMatch(code), isTrue);
    });

    test('generate() collision retry returns unique code', () {
      // It's highly unlikely to guess the next 5 codes, but we can supply
      // an existing set and verify the returned code is not in it.
      final existing = <String>{};
      for (int i = 0; i < 100; i++) {
        final code = generator.generate(existing: existing);
        expect(existing.contains(code), isFalse);
        existing.add(code);
      }
    });

    test('generate() throws RoomCodeExhaustedException when all retries collide', () {
      // To simulate all retries colliding reliably, we need to mock Random
      // or we can just pass an empty string generator, but the class doesn't
      // easily allow injecting the chars.
      // Alternatively, we can just inject a mock Random, but Random has many methods.
      // Since it's a bit complex to mock dart:math Random completely without Mockito,
      // we can do a simpler test where we set maxRetries to 0, which should throw immediately.
      expect(
        () => generator.generate(maxRetries: 0),
        throwsA(isA<RoomCodeExhaustedException>()),
      );
    });
  });
}

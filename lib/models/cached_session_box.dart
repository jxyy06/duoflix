import 'package:hive/hive.dart';

part 'cached_session_box.g.dart';

/// Hive-persisted session model.
///
/// The generated adapter [CachedSessionBoxAdapter] is produced by
/// running `dart run build_runner build`.
@HiveType(typeId: 0)
class CachedSessionBox extends HiveObject {
  @HiveField(0)
  late String userId;

  @HiveField(1)
  late String sessionToken;

  @HiveField(2)
  late DateTime expiresAt;
}

/// In-memory domain model derived from [CachedSessionBox].
class CachedSession {
  const CachedSession({
    required this.userId,
    required this.sessionToken,
    required this.expiresAt,
  });

  final String userId;
  final String sessionToken;
  final DateTime expiresAt;

  /// Returns `true` when the session has not yet expired.
  bool get isValid => DateTime.now().isBefore(expiresAt);

  factory CachedSession.fromBox(CachedSessionBox box) => CachedSession(
        userId: box.userId,
        sessionToken: box.sessionToken,
        expiresAt: box.expiresAt,
      );
}

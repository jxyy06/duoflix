// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'cached_session_box.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class CachedSessionBoxAdapter extends TypeAdapter<CachedSessionBox> {
  @override
  final int typeId = 0;

  @override
  CachedSessionBox read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return CachedSessionBox()
      ..userId = fields[0] as String
      ..sessionToken = fields[1] as String
      ..expiresAt = fields[2] as DateTime;
  }

  @override
  void write(BinaryWriter writer, CachedSessionBox obj) {
    writer
      ..writeByte(3)
      ..writeByte(0)
      ..write(obj.userId)
      ..writeByte(1)
      ..write(obj.sessionToken)
      ..writeByte(2)
      ..write(obj.expiresAt);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CachedSessionBoxAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}

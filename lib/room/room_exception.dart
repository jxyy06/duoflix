class RoomException implements Exception {
  const RoomException(this.message);
  final String message;
  
  @override 
  String toString() => 'RoomException: $message';
}

class RoomFullException extends RoomException {
  const RoomFullException() : super('Room is full');
}

class RoomNotFoundException extends RoomException {
  const RoomNotFoundException() : super('Room not found');
}

class RoomExpiredException extends RoomException {
  const RoomExpiredException() : super('Room is no longer active');
}

class KickedFromRoomException extends RoomException {
  const KickedFromRoomException() : super('You have been removed from this room');
}

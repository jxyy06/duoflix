import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:duoflix/state/webrtc_provider.dart';
import 'package:duoflix/sync/sync_message.dart';

class VideoSyncState {
  VideoSyncState({this.controller, this.peerHasSelectedFile = false});
  final VideoPlayerController? controller;
  final bool peerHasSelectedFile;
}

final videoSyncProvider = AsyncNotifierProvider<VideoSyncNotifier, VideoSyncState>(() {
  return VideoSyncNotifier();
});

class VideoSyncNotifier extends AsyncNotifier<VideoSyncState> {
  VideoPlayerController? _controller;
  StreamSubscription? _dataSub;
  bool _peerHasSelectedFile = false;

  @override
  Future<VideoSyncState> build() async {
    final webrtcState = ref.watch(webrtcProvider).value;

    if (webrtcState?.service != null) {
      _dataSub?.cancel();
      _dataSub = webrtcState!.service!.onDataMessage.listen(_handleRemoteMessage);
    }

    ref.onDispose(() {
      _dataSub?.cancel();
      _controller?.removeListener(() {});
      _controller?.dispose();
      _controller = null;
    });

    return VideoSyncState(
      controller: _controller,
      peerHasSelectedFile: _peerHasSelectedFile,
    );
  }

  Future<void> selectLocalFile(String filePath) async {
    final oldController = _controller;
    _controller = VideoPlayerController.file(File(filePath));
    await _controller!.initialize();

    // Guard: only update state if provider is still alive
    void listener() {
      if (!state.hasValue) return;
      try {
        state = AsyncValue.data(VideoSyncState(
          controller: _controller,
          peerHasSelectedFile: _peerHasSelectedFile,
        ));
      } catch (_) {
        // Provider was disposed — ignore
      }
    }

    _controller!.addListener(listener);

    state = AsyncValue.data(VideoSyncState(
      controller: _controller,
      peerHasSelectedFile: _peerHasSelectedFile,
    ));

    // Cleanup old controller AFTER new one is ready
    await oldController?.dispose();

    // Notify peer
    _sendSyncMessage(const SyncMessage(type: SyncMessageType.fileSelected));
  }

  void _sendSyncMessage(SyncMessage msg) {
    final webrtcState = ref.read(webrtcProvider).value;
    webrtcState?.service?.sendDataMessage(msg.stringify());
  }

  void _handleRemoteMessage(String data) {
    final msg = SyncMessage.fromString(data);
    
    switch (msg.type) {
      case SyncMessageType.fileSelected:
        _peerHasSelectedFile = true;
        state = AsyncValue.data(VideoSyncState(
          controller: _controller,
          peerHasSelectedFile: _peerHasSelectedFile,
        ));
        break;
      case SyncMessageType.play:
        if (_controller != null) {
          if (msg.position != null) {
            _controller!.seekTo(Duration(milliseconds: msg.position!));
          }
          _controller!.play();
        }
        break;
      case SyncMessageType.pause:
        if (_controller != null) {
          if (msg.position != null) {
            _controller!.seekTo(Duration(milliseconds: msg.position!));
          }
          _controller!.pause();
        }
        break;
      case SyncMessageType.seek:
        if (_controller != null && msg.position != null) {
          _controller!.seekTo(Duration(milliseconds: msg.position!));
        }
        break;
      case SyncMessageType.unknown:
        break;
    }
  }

  // --- Manual UI Controls that broadcast to the peer ---

  Future<void> play() async {
    if (_controller == null) return;
    await _controller!.play();
    _sendSyncMessage(SyncMessage(
      type: SyncMessageType.play, 
      position: _controller!.value.position.inMilliseconds,
    ));
  }

  Future<void> pause() async {
    if (_controller == null) return;
    await _controller!.pause();
    _sendSyncMessage(SyncMessage(
      type: SyncMessageType.pause, 
      position: _controller!.value.position.inMilliseconds,
    ));
  }

  Future<void> seekTo(Duration position) async {
    if (_controller == null) return;
    await _controller!.seekTo(position);
    _sendSyncMessage(SyncMessage(
      type: SyncMessageType.seek, 
      position: position.inMilliseconds,
    ));
  }
}

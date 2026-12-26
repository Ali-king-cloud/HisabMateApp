import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

/// One bounded, in-memory recording. No file path or background recorder.
class VoiceCapture {
  final _recorder = AudioRecorder();
  final _bytes = BytesBuilder(copy: true);
  StreamSubscription<Uint8List>? _stream;
  Timer? timer;
  bool closed = false;
  Future<void> start(
    void Function(double) level,
    void Function() limit,
    void Function() failed,
  ) async {
    if (!await _recorder.hasPermission() || closed) {
      throw StateError('Microphone unavailable');
    }
    final stream = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ),
    );
    if (closed) {
      return;
    }
    _stream = stream.listen((chunk) {
      if (closed) {
        return;
      }
      if (_bytes.length + chunk.length > 960000) {
        limit();
        return;
      }
      _bytes.add(chunk);
      final data = ByteData.sublistView(chunk);
      int peak = 0;
      for (int i = 0; i + 1 < data.lengthInBytes; i += 16) {
        final value = data.getInt16(i, Endian.little).abs();
        if (value > peak) {
          peak = value;
        }
      }
      level((peak / 12000).clamp(0, 1));
    }, onError: (Object _) => failed());
    timer = Timer(const Duration(seconds: 30), limit);
  }

  Future<Uint8List> finish() async {
    timer?.cancel();
    await _recorder.stop();
    final bytes = _bytes.takeBytes();
    if (bytes.length < 8000) {
      throw StateError('Too short');
    }
    return bytes;
  }

  Future<void> dispose() async {
    if (closed) {
      return;
    }
    closed = true;
    timer?.cancel();
    _bytes.clear();
    await _stream?.cancel();
    await _recorder.dispose();
  }
}

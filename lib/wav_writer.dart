import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

const int wavSampleRate = 16000;
const int wavChannels = 1;
const int wavBitsPerSample = 16;
const int wavHeaderBytes = 44;

/// PCM WAV header for mono 16-bit little-endian audio at [wavSampleRate].
/// [dataBytes] is the size of the `data` chunk (zero until the recording stops).
Uint8List wavHeader(int dataBytes) {
  final header = ByteData(wavHeaderBytes);
  void ascii(int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      header.setUint8(offset + i, value.codeUnitAt(i));
    }
  }

  final blockAlign = wavChannels * (wavBitsPerSample ~/ 8);
  ascii(0, 'RIFF');
  header.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, wavChannels, Endian.little);
  header.setUint32(24, wavSampleRate, Endian.little);
  header.setUint32(28, wavSampleRate * blockAlign, Endian.little);
  header.setUint16(32, blockAlign, Endian.little);
  header.setUint16(34, wavBitsPerSample, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, dataBytes, Endian.little);
  return header.buffer.asUint8List();
}

/// Streams PCM16 into a WAV file and patches the RIFF sizes when [close] runs.
class WavWriter {
  WavWriter._(this._file);

  final RandomAccessFile _file;
  int _dataBytes = 0;
  bool _closed = false;

  int get dataBytes => _dataBytes;

  static Future<WavWriter> open(String path) async {
    final file = File(path);
    final parent = file.parent;
    if (!parent.existsSync()) {
      await parent.create(recursive: true);
    }
    final handle = await file.open(mode: FileMode.write);
    final writer = WavWriter._(handle);
    await handle.writeFrom(wavHeader(0));
    await handle.flush();
    return writer;
  }

  Future<void> add(Uint8List pcm) async {
    if (_closed) {
      throw StateError('WAV writer is closed');
    }
    if (pcm.isEmpty) return;
    await _file.writeFrom(pcm);
    await _file.flush();
    _dataBytes += pcm.length;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final size = ByteData(4);
    size.setUint32(0, 36 + _dataBytes, Endian.little);
    await _file.setPosition(4);
    await _file.writeFrom(size.buffer.asUint8List());
    size.setUint32(0, _dataBytes, Endian.little);
    await _file.setPosition(40);
    await _file.writeFrom(size.buffer.asUint8List());
    await _file.flush();
    await _file.close();
  }
}

/// Writes PCM on a background isolate so the UI isolate only forwards frames.
class BackgroundWavWriter {
  BackgroundWavWriter._(this._send);

  final SendPort _send;
  bool _closed = false;

  static Future<BackgroundWavWriter> start(String path) async {
    final ready = ReceivePort();
    try {
      await Isolate.spawn(_wavIsolateMain, (ready.sendPort, path));
      final message = await ready.first;
      if (message is! SendPort) {
        throw StateError(message.toString());
      }
      return BackgroundWavWriter._(message);
    } finally {
      ready.close();
    }
  }

  void add(Uint8List pcm) {
    if (_closed || pcm.isEmpty) return;
    _send.send(pcm);
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final done = ReceivePort();
    try {
      _send.send(done.sendPort);
      final result = await done.first;
      if (result != null) {
        throw StateError(result.toString());
      }
    } finally {
      done.close();
    }
  }
}

Future<void> _wavIsolateMain((SendPort, String) message) async {
  final (reply, path) = message;
  final incoming = ReceivePort();
  WavWriter writer;
  try {
    writer = await WavWriter.open(path);
  } catch (error) {
    reply.send(error.toString());
    return;
  }
  reply.send(incoming.sendPort);

  Object? failure;
  await for (final event in incoming) {
    if (event is Uint8List) {
      if (failure != null) continue;
      try {
        await writer.add(event);
      } catch (error) {
        failure = error;
      }
    } else if (event is SendPort) {
      try {
        await writer.close();
        event.send(failure?.toString());
      } catch (error) {
        event.send(error.toString());
      }
      incoming.close();
      return;
    }
  }
}

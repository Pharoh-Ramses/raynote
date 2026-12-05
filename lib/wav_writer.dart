import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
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

/// Computes a normalized RMS loudness value (`0.0` to `1.0`) from PCM16
/// little-endian audio bytes, shaped with a gentle speech-friendly curve.
double computePcm16Rms(Uint8List pcm) {
  final sampleCount = pcm.length ~/ 2;
  if (sampleCount == 0) return 0.0;
  final view = ByteData.sublistView(pcm);
  double sumSquares = 0;
  for (var i = 0; i < sampleCount; i++) {
    final sample = view.getInt16(i * 2, Endian.little) / 32768.0;
    sumSquares += sample * sample;
  }
  final rms = math.sqrt(sumSquares / sampleCount);
  // Speech typically sits around -24 dB to -6 dB; boost gently for visual clarity.
  return math.pow((rms * 3.4).clamp(0.0, 1.0), 0.72).toDouble();
}

/// Extracts [bars] normalized amplitude values (`0.08` to `1.0`) from a PCM16
/// WAV file for waveform visualization and scrubbing.
Future<List<double>> extractWavWaveform(File file, {int bars = 56}) async {
  if (bars <= 0 || !file.existsSync()) return const [];
  final length = await file.length();
  final dataBytes = length - wavHeaderBytes;
  final totalSamples = dataBytes ~/ 2;
  if (totalSamples <= 0) {
    return List<double>.filled(bars, 0.12);
  }

  final handle = await file.open(mode: FileMode.read);
  try {
    final result = List<double>.filled(bars, 0.1);
    final samplesPerBar = totalSamples / bars;
    // Sample at most 160 points per bar to stay instant even on hour-long files.
    const maxSamplesPerBucket = 160;
    final sampleBuf = Uint8List(2);

    double maxPeak = 0.001;
    final rawLevels = List<double>.filled(bars, 0.0);

    for (var b = 0; b < bars; b++) {
      final startSample = (b * samplesPerBar).floor();
      final endSample = math.min(
        totalSamples,
        math.max(startSample + 1, ((b + 1) * samplesPerBar).floor()),
      );
      final bucketSamples = endSample - startSample;
      final stride = math.max(1, bucketSamples ~/ maxSamplesPerBucket);

      if (bucketSamples <= 2048) {
        final byteStart = wavHeaderBytes + startSample * 2;
        await handle.setPosition(byteStart);
        final chunk = await handle.read(bucketSamples * 2);
        final view = ByteData.sublistView(chunk);
        final count = chunk.length ~/ 2;
        double sumSq = 0;
        var sampled = 0;
        for (var i = 0; i < count; i += stride) {
          final v = view.getInt16(i * 2, Endian.little) / 32768.0;
          sumSq += v * v;
          sampled++;
        }
        final rms = sampled > 0 ? math.sqrt(sumSq / sampled) : 0.0;
        rawLevels[b] = rms;
        if (rms > maxPeak) maxPeak = rms;
      } else {
        double sumSq = 0;
        var sampled = 0;
        for (var s = startSample; s < endSample; s += stride) {
          await handle.setPosition(wavHeaderBytes + s * 2);
          final read = await handle.readInto(sampleBuf);
          if (read < 2) break;
          final v =
              ByteData.sublistView(sampleBuf).getInt16(0, Endian.little) /
              32768.0;
          sumSq += v * v;
          sampled++;
        }
        final rms = sampled > 0 ? math.sqrt(sumSq / sampled) : 0.0;
        rawLevels[b] = rms;
        if (rms > maxPeak) maxPeak = rms;
      }
    }

    for (var b = 0; b < bars; b++) {
      final normalized = (rawLevels[b] / maxPeak).clamp(0.0, 1.0);
      result[b] = 0.1 + 0.9 * math.pow(normalized, 0.75).toDouble();
    }
    return result;
  } finally {
    await handle.close();
  }
}

/// Generates a soft spoken-cadence harmonic PCM16 clip for debug previews/tests.
Uint8List generateSamplePcm16({Duration duration = const Duration(seconds: 18)}) {
  final sampleCount = (wavSampleRate * duration.inMilliseconds) ~/ 1000;
  final bytes = Uint8List(sampleCount * 2);
  final view = ByteData.sublistView(bytes);
  for (var i = 0; i < sampleCount; i++) {
    final t = i / wavSampleRate;
    // Natural phrase rhythm with pauses so the waveform looks realistic.
    final phrase = 0.5 + 0.5 * math.sin(t * 1.15);
    final syllable = 0.5 + 0.5 * math.sin(t * 9.3 + math.sin(t * 2.1));
    final pauseGate =
        ((t > 3.6 && t < 4.4) || (t > 9.4 && t < 10.3) || (t > 14.8 && t < 15.4))
        ? 0.08
        : 1.0;
    final env = (0.12 + 0.88 * phrase * syllable) * pauseGate;
    final tone =
        0.55 * math.sin(2 * math.pi * 220 * t) +
        0.30 * math.sin(2 * math.pi * 330 * t) +
        0.15 * math.sin(2 * math.pi * 440 * t);
    final sample = (tone * env * 12000).round().clamp(-32768, 32767);
    view.setInt16(i * 2, sample, Endian.little);
  }
  return bytes;
}

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:glasses_recorder/wav_writer.dart';

void main() {
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('wav_writer_test');
  });

  tearDown(() async {
    if (temp.existsSync()) {
      await temp.delete(recursive: true);
    }
  });

  test('header fields describe PCM16 mono 16 kHz', () {
    final header = wavHeader(6);
    expect(ascii(header, 0, 4), 'RIFF');
    expect(u32(header, 4), 42);
    expect(ascii(header, 8, 4), 'WAVE');
    expect(ascii(header, 12, 4), 'fmt ');
    expect(u32(header, 16), 16);
    expect(u16(header, 20), 1);
    expect(u16(header, 22), 1);
    expect(u32(header, 24), 16000);
    expect(u32(header, 28), 32000);
    expect(u16(header, 32), 2);
    expect(u16(header, 34), 16);
    expect(ascii(header, 36, 4), 'data');
    expect(u32(header, 40), 6);
    expect(header.length, wavHeaderBytes);
  });

  test(
    'streaming write keeps zero sizes until close, then byte-exact PCM',
    () async {
      final pcm = Uint8List.fromList([0x01, 0x00, 0xFF, 0x7F, 0x00, 0x80]);
      final path = '${temp.path}/one.wav';
      final writer = await WavWriter.open(path);
      await writer.add(Uint8List.sublistView(pcm, 0, 2));
      await writer.add(Uint8List(0));
      await writer.add(Uint8List.sublistView(pcm, 2));

    final partial = await File(path).readAsBytes();
    expect(partial.length, wavHeaderBytes + pcm.length);
    expect(u32(partial, 4), 36);
    expect(u32(partial, 40), 0);
    expect(partial.sublist(wavHeaderBytes), pcm);

      await writer.close();
      await writer.close();

      final done = await File(path).readAsBytes();
      expectPcmWav(done, pcm);
    },
  );

  test('empty recording is a header with zero data size', () async {
    final path = '${temp.path}/empty.wav';
    final writer = await WavWriter.open(path);
    await writer.close();
    final bytes = await File(path).readAsBytes();
    expect(bytes, wavHeader(0));
    expect(bytes.length, 44);
  });

  test('background isolate writes the same bytes', () async {
    final first = Uint8List.fromList([0x34, 0x12]);
    final second = Uint8List.fromList([0xFF, 0xFF, 0x00, 0x00]);
    final path = '${temp.path}/bg.wav';
    final writer = await BackgroundWavWriter.start(path);
    writer.add(first);
    writer.add(second);
    await writer.close();

    final bytes = await File(path).readAsBytes();
    expectPcmWav(bytes, Uint8List.fromList([...first, ...second]));
  });
}

void expectPcmWav(Uint8List bytes, Uint8List pcm) {
  expect(ascii(bytes, 0, 4), 'RIFF');
  expect(u32(bytes, 4), 36 + pcm.length);
  expect(ascii(bytes, 8, 4), 'WAVE');
  expect(ascii(bytes, 12, 4), 'fmt ');
  expect(u32(bytes, 16), 16);
  expect(u16(bytes, 20), 1);
  expect(u16(bytes, 22), wavChannels);
  expect(u32(bytes, 24), wavSampleRate);
  expect(u32(bytes, 28), wavSampleRate * wavChannels * (wavBitsPerSample ~/ 8));
  expect(u16(bytes, 32), wavChannels * (wavBitsPerSample ~/ 8));
  expect(u16(bytes, 34), wavBitsPerSample);
  expect(ascii(bytes, 36, 4), 'data');
  expect(u32(bytes, 40), pcm.length);
  expect(bytes.sublist(wavHeaderBytes), pcm);
  expect(bytes.length, wavHeaderBytes + pcm.length);
}

int u16(Uint8List bytes, int offset) {
  return ByteData.sublistView(bytes).getUint16(offset, Endian.little);
}

int u32(Uint8List bytes, int offset) {
  return ByteData.sublistView(bytes).getUint32(offset, Endian.little);
}

String ascii(Uint8List bytes, int offset, int length) {
  return String.fromCharCodes(bytes.sublist(offset, offset + length));
}

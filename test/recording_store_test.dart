import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:glasses_recorder/models/app_settings.dart';
import 'package:glasses_recorder/models/recording.dart';
import 'package:glasses_recorder/services/recording_store.dart';
import 'package:glasses_recorder/theme.dart';
import 'package:glasses_recorder/wav_writer.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory temp;
  late RecordingStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('recording_store_test');
    store = RecordingStore(directoryOverride: temp);
  });

  tearDown(() async {
    if (temp.existsSync()) {
      await temp.delete(recursive: true);
    }
  });

  test('computePcm16Rms distinguishes silence from loud signal', () {
    final silence = Uint8List(64);
    expect(computePcm16Rms(silence), 0.0);

    final loud = Uint8List(64);
    final view = ByteData.sublistView(loud);
    for (var i = 0; i < 32; i++) {
      view.setInt16(i * 2, i.isEven ? 16000 : -16000, Endian.little);
    }
    expect(computePcm16Rms(loud), greaterThan(0.8));
  });

  test('extractWavWaveform returns normalized bars for generated WAV', () async {
    final path = '${temp.path}/wave.wav';
    final writer = await WavWriter.open(path);
    await writer.add(generateSamplePcm16(duration: const Duration(seconds: 2)));
    await writer.close();

    final bars = await extractWavWaveform(File(path), bars: 32);
    expect(bars.length, 32);
    for (final bar in bars) {
      expect(bar, inInclusiveRange(0.08, 1.0));
    }
  });

  test('RecordingStore persists sample note, edits, and deletes sidecar', () async {
    final created = await store.createSampleRecording();
    expect(created.file.existsSync(), isTrue);
    expect(created.hasSummary, isTrue);
    expect(created.hasTranscript, isTrue);
    expect(created.segments.length, greaterThanOrEqualTo(3));

    final loaded = await store.loadAll();
    expect(loaded.length, 1);
    expect(loaded.first.title, created.title);
    expect(loaded.first.summary?.actionItems.length, 3);

    // Toggle an action item and rename
    final summary = loaded.first.summary!;
    final toggled = loaded.first.copyWith(
      title: 'Renamed Sync',
      summary: summary.copyWith(
        actionItems: [
          summary.actionItems.first.copyWith(completed: true),
          ...summary.actionItems.skip(1),
        ],
      ),
    );
    await store.saveNote(toggled);

    final reloaded = await store.loadAll();
    expect(reloaded.first.title, 'Renamed Sync');
    expect(reloaded.first.summary!.actionItems.first.completed, isTrue);
    expect(reloaded.first.toMarkdown(), contains('- [x] '));

    await store.deleteNote(reloaded.first);
    expect(await store.loadAll(), isEmpty);
    expect(temp.listSync(), isEmpty);
  });

  test('RecordingStore persists AppSettings cleanly', () async {
    expect((await store.loadSettings()).isConfigured, isFalse);

    const updated = AppSettings(
      provider: AiProvider.groq,
      apiKey: 'gsk_test_123',
      defaultTemplate: SummaryTemplate.meeting,
      autoTranscribe: false,
      themeMode: AppThemeMode.light,
    );
    await store.saveSettings(updated);

    final loaded = await store.loadSettings();
    expect(loaded.provider, AiProvider.groq);
    expect(loaded.apiKey, 'gsk_test_123');
    expect(loaded.effectiveTranscriptionModel, 'whisper-large-v3-turbo');
    expect(loaded.defaultTemplate, SummaryTemplate.meeting);
    expect(loaded.autoTranscribe, isFalse);
    expect(loaded.themeMode, AppThemeMode.light);
    expect(loaded.themeMode.themeMode, ThemeMode.light);
    expect(loaded.isConfigured, isTrue);
  });

  test('light and dark themes expose matching AppPalette extensions', () {
    final light = buildLightTheme();
    final dark = buildDarkTheme();
    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);
    expect(light.extension<AppPalette>(), AppPalette.light);
    expect(dark.extension<AppPalette>(), AppPalette.dark);
  });
}

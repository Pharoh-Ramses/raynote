import 'dart:convert';
import 'dart:io';

import 'package:glasses_recorder/models/app_settings.dart';
import 'package:glasses_recorder/models/recording.dart';
import 'package:glasses_recorder/wav_writer.dart';
import 'package:path_provider/path_provider.dart';

class RecordingStore {
  RecordingStore({this.directoryOverride});

  final Directory? directoryOverride;

  Future<Directory> _directory() async {
    return directoryOverride ?? await getApplicationDocumentsDirectory();
  }

  File _sidecarFor(File wavFile) {
    final path = wavFile.path;
    final stem = path.toLowerCase().endsWith('.wav')
        ? path.substring(0, path.length - 4)
        : path;
    return File('$stem.json');
  }

  Future<File> _settingsFile() async {
    final dir = await _directory();
    return File('${dir.path}/glasses_recorder_settings.json');
  }

  Future<AppSettings> loadSettings() async {
    final file = await _settingsFile();
    if (!file.existsSync()) return const AppSettings();
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        return AppSettings.fromJson(decoded.cast<String, Object?>());
      }
    } catch (_) {
      // Fall back to defaults if the file is malformed.
    }
    return const AppSettings();
  }

  Future<void> saveSettings(AppSettings settings) async {
    final file = await _settingsFile();
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(settings.toJson()),
    );
  }

  Future<List<RecordingNote>> loadAll() async {
    final dir = await _directory();
    if (!dir.existsSync()) return const [];
    final wavFiles =
        dir
            .listSync()
            .whereType<File>()
            .where((file) => file.path.toLowerCase().endsWith('.wav'))
            .toList();

    final notes = <RecordingNote>[];
    for (final wav in wavFiles) {
      final bytes = wav.lengthSync();
      Map<String, Object?>? sidecarJson;
      final sidecar = _sidecarFor(wav);
      if (sidecar.existsSync()) {
        try {
          final decoded = jsonDecode(await sidecar.readAsString());
          if (decoded is Map) {
            sidecarJson = decoded.cast<String, Object?>();
          }
        } catch (_) {
          // Ignore corrupt sidecar and rebuild defaults from WAV.
        }
      }
      var note = RecordingNote.fromFileAndSidecar(wav, bytes, sidecarJson);
      if (note.waveform.isEmpty && bytes > wavHeaderBytes) {
        final bars = await extractWavWaveform(wav);
        note = note.copyWith(waveform: bars);
        await saveNote(note);
      }
      notes.add(note);
    }

    notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return notes;
  }

  Future<void> saveNote(RecordingNote note) async {
    final sidecar = _sidecarFor(note.file);
    await sidecar.writeAsString(
      const JsonEncoder.withIndent('  ').convert(note.toSidecarJson()),
    );
  }

  Future<void> deleteNote(RecordingNote note) async {
    if (note.file.existsSync()) {
      await note.file.delete();
    }
    final sidecar = _sidecarFor(note.file);
    if (sidecar.existsSync()) {
      await sidecar.delete();
    }
  }

  /// Creates a real playable sample WAV + Plaud-style transcript & summary so
  /// the full UI can be previewed in an emulator without physical glasses.
  Future<RecordingNote> createSampleRecording() async {
    final dir = await _directory();
    final now = DateTime.now();
    final stamp = now.toIso8601String().replaceAll(':', '-');
    final wavPath = '${dir.path}/glasses-$stamp.wav';
    final pcm = generateSamplePcm16(duration: const Duration(seconds: 22));
    final writer = await WavWriter.open(wavPath);
    await writer.add(pcm);
    await writer.close();

    final wavFile = File(wavPath);
    final waveform = await extractWavWaveform(wavFile);
    final segments = const [
      TranscriptSegment(
        startSeconds: 0.0,
        endSeconds: 5.5,
        text:
            'Quick walk-and-talk note from the Ray-Ban glasses after the product sync.',
      ),
      TranscriptSegment(
        startSeconds: 5.5,
        endSeconds: 11.8,
        text:
            'Main takeaway: ship the mobile capture flow first, keep one-tap recording front and center, and auto-summarize notes right after stopping.',
      ),
      TranscriptSegment(
        startSeconds: 11.8,
        endSeconds: 17.5,
        text:
            'We should test outdoors near traffic tomorrow morning to verify the glasses microphone clarity against wind noise.',
      ),
      TranscriptSegment(
        startSeconds: 17.5,
        endSeconds: 22.0,
        text:
            'Also send Alex the updated API spec before noon and block thirty minutes for QA on the Pixel.',
      ),
    ];

    final fullTranscript = segments.map((s) => s.text).join(' ');
    final note = RecordingNote(
      file: wavFile,
      bytes: wavFile.lengthSync(),
      createdAt: now,
      title: 'Product Sync Walk-and-Talk',
      waveform: waveform,
      transcript: fullTranscript,
      segments: segments,
      summary: NoteSummary(
        overview:
            'Post-sync voice memo capturing launch priorities for RayNote, outdoor mic verification plans, and immediate follow-ups for tomorrow morning.',
        keyPoints: const [
          'Prioritize the one-tap mobile capture and auto-summary workflow for v1.',
          'Validate Ray-Ban Meta glasses mic quality outdoors in wind and street noise.',
          'Reserve dedicated QA time on the Pixel 10 Pro XL before cutting a build.',
        ],
        actionItems: const [
          ActionItem(text: 'Test outdoor glasses mic recording tomorrow morning'),
          ActionItem(text: 'Send updated API spec to Alex before 12:00 PM'),
          ActionItem(text: 'Block 30 minutes for end-to-end Pixel QA'),
        ],
        template: SummaryTemplate.smartNote,
        generatedAt: now,
      ),
      status: TranscriptionStatus.ready,
      userNotes: 'Recorded outdoors — voice isolation sounded crisp.',
      isSample: true,
    );

    await saveNote(note);
    return note;
  }
}

import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_meta_wearables_dat/flutter_meta_wearables_dat.dart';
import 'package:glasses_recorder/models/app_settings.dart';
import 'package:glasses_recorder/models/recording.dart';
import 'package:glasses_recorder/screens/note_detail_screen.dart';
import 'package:glasses_recorder/screens/settings_screen.dart';
import 'package:glasses_recorder/services/recording_keep_alive.dart';
import 'package:glasses_recorder/services/recording_store.dart';
import 'package:glasses_recorder/services/stream_session_stop_gate.dart';
import 'package:glasses_recorder/services/transcription_service.dart';
import 'package:glasses_recorder/theme.dart';
import 'package:glasses_recorder/wav_writer.dart';
import 'package:glasses_recorder/widgets/glasses_status_pill.dart';
import 'package:glasses_recorder/widgets/recording_sheet.dart';
import 'package:glasses_recorder/widgets/waveform_view.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

enum _LibraryFilter { all, transcribed, audioOnly }

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.store,
    this.transcriptionService,
    this.onThemeModeChanged,
  });

  final RecordingStore? store;
  final TranscriptionService? transcriptionService;
  final ValueChanged<AppThemeMode>? onThemeModeChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final RecordingStore _store;
  late final TranscriptionService _transcriptionService;
  late final bool _ownsTranscriptionService;

  final AudioPlayer _player = AudioPlayer();
  final AppLinks _links = AppLinks();
  final TextEditingController _searchController = TextEditingController();

  StreamSubscription<RegistrationState>? _registrationSub;
  StreamSubscription<bool>? _deviceSub;
  StreamSubscription<StreamSessionState>? _sessionSub;
  StreamSubscription<StreamSessionError>? _sessionErrorSub;
  StreamSubscription<Uri>? _linkSub;
  StreamSubscription<PlayerState>? _playerSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Uint8List>? _audioSub;
  Timer? _timer;

  RegistrationState? _registration;
  bool _deviceAvailable = false;
  String? _message;
  bool _busy = false;
  bool _stopping = false;
  bool _recording = false;
  DateTime? _startedAt;
  Duration _elapsed = Duration.zero;
  int _capturedBytes = wavHeaderBytes;
  final List<double> _liveLevels = [];
  DateTime _lastLevelUpdate = DateTime.fromMillisecondsSinceEpoch(0);

  AppSettings _settings = const AppSettings();
  List<RecordingNote> _notes = [];
  String _searchQuery = '';
  _LibraryFilter _filter = _LibraryFilter.all;

  String? _playingPath;
  bool _playing = false;
  Duration _playingPosition = Duration.zero;

  BackgroundWavWriter? _writer;
  String? _activeRecordingPath;
  final RecordingKeepAlive _keepAlive = RecordingKeepAlive();
  final StreamSessionStopGate _stopGate = StreamSessionStopGate();
  bool _keepAliveArmed = false;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? RecordingStore();
    _ownsTranscriptionService = widget.transcriptionService == null;
    _transcriptionService =
        widget.transcriptionService ?? TranscriptionService();

    _registrationSub = MetaWearablesDat.registrationStateStream().listen(
      (state) {
        if (!mounted) return;
        setState(() => _registration = state);
      },
      onError: (Object error) {
        _setMessage(_describeRegistrationError(error));
      },
    );
    _deviceSub = MetaWearablesDat.activeDeviceStream().listen((available) {
      if (!mounted) return;
      setState(() => _deviceAvailable = available);
    });
    _sessionSub = MetaWearablesDat.streamSessionStateStream().listen((state) {
      // Android replays STOPPED as soon as the stream is attached, before
      // Stream.start(). That idle value must not cancel this take.
      if (!_stopGate.shouldEndRecording(state)) return;
      if (_recording || _writer != null) {
        unawaited(_stop(sessionAlreadyStopped: true));
      }
    });
    _keepAlive.listenForStop(() {
      if (!_recording || _stopping) return;
      unawaited(_stop());
    });
    _sessionErrorSub = MetaWearablesDat.streamSessionErrorStream().listen((
      error,
    ) {
      if (error.code == 'stoppedForBackground') {
        if (_recording || _writer != null) {
          _setMessage(
            'Recording stopped when the phone left the foreground. '
            'Audio saved up to that point is in your notes.',
          );
        }
        return;
      }
      _setMessage(error.message);
    });
    _linkSub = _links.uriLinkStream.listen((uri) {
      unawaited(_handleLink(uri));
    });
    _playerSub = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      final completed = state.processingState == ProcessingState.completed;
      setState(() {
        _playing = state.playing && !completed;
        if (completed) _playingPosition = Duration.zero;
      });
      if (completed) {
        unawaited(_player.stop());
      }
    });
    _positionSub = _player.positionStream.listen((pos) {
      if (!mounted) return;
      setState(() => _playingPosition = pos);
    });

    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    final settings = await _store.loadSettings();
    final notes = await _store.loadAll();
    if (mounted) {
      setState(() {
        _settings = settings;
        _notes = notes;
      });
      widget.onThemeModeChanged?.call(settings.themeMode);
    }
    try {
      final granted = await MetaWearablesDat.requestAndroidPermissions();
      if (!mounted) return;
      if (!granted) {
        _setMessage('Bluetooth permission is required to connect the glasses.');
        return;
      }
      final initial = await _links.getInitialLink();
      if (initial != null) await _handleLink(initial);
      final state = await MetaWearablesDat.getRegistrationState();
      if (!mounted) return;
      setState(() => _registration = state);
    } on PlatformException catch (error) {
      _setMessage(error.message ?? error.code);
    }
  }

  Future<void> _handleLink(Uri uri) async {
    try {
      final granted = await MetaWearablesDat.requestAndroidPermissions();
      if (!granted) {
        _setMessage(
          'Bluetooth permission is required to finish connecting the glasses.',
        );
        return;
      }
      final handled = await MetaWearablesDat.handleUrl(uri.toString());
      if (!handled) return;
      await MetaWearablesDat.restartActiveDeviceMonitoring();
      final state = await MetaWearablesDat.getRegistrationState();
      if (!mounted) return;
      setState(() {
        _registration = state;
        _message = state == RegistrationState.registered
            ? null
            : 'Returned from Meta AI.';
      });
      if (state == RegistrationState.registered) {
        _showSnack('Ray-Ban Meta glasses connected.');
      }
    } on PlatformException catch (error) {
      _setMessage(error.message ?? error.code);
    }
  }

  Future<void> _connect() async {
    if (_busy || _recording) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final granted = await MetaWearablesDat.requestAndroidPermissions();
      if (!granted) {
        _setMessage(
          'Bluetooth permission was denied. The glasses cannot connect.',
        );
        return;
      }
      final started = await MetaWearablesDat.startRegistration();
      if (!started) {
        _setMessage('Meta AI did not start registration.');
      }
    } on PlatformException catch (error) {
      _setMessage(error.message ?? 'Registration failed (${error.code}).');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    if (_busy || _recording || _stopping) return;
    if (_playing) {
      await _player.pause();
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    StreamSubscription<Uint8List>? audio;
    BackgroundWavWriter? writer;
    String? path;
    try {
      final androidOk = await MetaWearablesDat.requestAndroidPermissions();
      if (!androidOk) {
        _setMessage(
          'Android Bluetooth permission was denied. Recording did not start.',
        );
        return;
      }
      final camera = await MetaWearablesDat.requestCameraPermission();
      final microphone = await MetaWearablesDat.requestMicrophonePermission();
      if (!microphone) {
        _setMessage(
          'Microphone permission was denied. Recording did not start.',
        );
        return;
      }
      if (!camera) {
        _setMessage(
          'Camera permission was denied. Recording did not start. '
          'The glasses microphone only works while a camera stream is allowed.',
        );
        return;
      }

      // Foreground start: Android 14+ rejects a background launch of the
      // service, and DAT refuses a new session once the app is backgrounded.
      await _keepAlive.arm();
      _keepAliveArmed = true;

      final directory = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      path = '${directory.path}/glasses-$stamp.wav';
      writer = await BackgroundWavWriter.start(path);
      _liveLevels.clear();
      _capturedBytes = wavHeaderBytes;
      _activeRecordingPath = path;

      audio = MetaWearablesDat.audioFramesStream().listen(
        (frame) {
          writer?.add(frame);
          _capturedBytes += frame.length;
          final now = DateTime.now();
          if (now.difference(_lastLevelUpdate).inMilliseconds >= 75) {
            _lastLevelUpdate = now;
            final level = computePcm16Rms(frame);
            if (mounted) {
              setState(() {
                _liveLevels.add(level);
                if (_liveLevels.length > 60) {
                  _liveLevels.removeAt(0);
                }
              });
            }
          }
        },
        onError: (Object error) {
          _setMessage('Audio stream error: $error');
        },
      );
      _writer = writer;
      _audioSub = audio;
      // Audio rides the camera stream. This app does not show the video texture.
      await MetaWearablesDat.startStreamSession(null, audio: true);
      if (!mounted || _writer != writer) {
        if (_writer == writer) await _failStart(audio, writer, path);
        return;
      }
      setState(() {
        _recording = true;
        _writer = writer;
        _audioSub = audio;
        _startedAt = DateTime.now();
        _elapsed = Duration.zero;
        _message = null;
      });
      _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
        final started = _startedAt;
        if (!mounted || started == null) return;
        setState(() => _elapsed = DateTime.now().difference(started));
      });
    } on CameraPermissionException catch (error) {
      await _failStart(audio, writer, path);
      _setMessage('${error.message} Recording did not start.');
    } on PlatformException catch (error) {
      await _failStart(audio, writer, path);
      _setMessage(
        error.message ?? 'Could not start recording (${error.code}).',
      );
    } catch (error) {
      await _failStart(audio, writer, path);
      _setMessage('Could not start recording: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop({bool sessionAlreadyStopped = false}) async {
    if (_stopping || (!_recording && _writer == null)) return;
    _stopping = true;
    _timer?.cancel();
    _timer = null;
    final audio = _audioSub;
    final writer = _writer;
    final finishedPath = _activeRecordingPath;
    _audioSub = null;
    _writer = null;
    _activeRecordingPath = null;
    if (mounted) setState(() {});

    try {
      if (!sessionAlreadyStopped) {
        await MetaWearablesDat.stopStreamSession(null);
      }
    } on PlatformException catch (error) {
      _setMessage(error.message ?? error.code);
    }
    await audio?.cancel();
    try {
      await writer?.close();
    } catch (error) {
      _setMessage('Could not finish the WAV file: $error');
    }
    // Drop the service only after the WAV header is patched. While the phone
    // is locked, that keep-alive is what lets this finish.
    await _disarmKeepAlive();

    _recording = false;
    _startedAt = null;
    _stopping = false;
    if (mounted) setState(() {});

    await _refreshNotes();

    if (finishedPath != null &&
        _settings.autoTranscribe &&
        _settings.isConfigured) {
      final created = _notes
          .where((n) => n.file.path == finishedPath)
          .firstOrNull;
      if (created != null && created.duration.inMilliseconds >= 500) {
        unawaited(_transcribeNoteInBackground(created));
      }
    }
  }

  Future<void> _failStart(
    StreamSubscription<Uint8List>? audio,
    BackgroundWavWriter? writer,
    String? path,
  ) async {
    if (writer != null && _writer == writer) {
      _writer = null;
      _audioSub = null;
      _activeRecordingPath = null;
    }
    await _discardCapture(audio, writer, path);
    await _disarmKeepAlive();
  }

  Future<void> _disarmKeepAlive() async {
    if (!_keepAliveArmed) return;
    _keepAliveArmed = false;
    try {
      await _keepAlive.disarm();
    } on PlatformException catch (error) {
      _setMessage(error.message ?? error.code);
    }
  }

  Future<void> _discardCapture(
    StreamSubscription<Uint8List>? audio,
    BackgroundWavWriter? writer,
    String? path,
  ) async {
    await audio?.cancel();
    try {
      await writer?.close();
    } catch (_) {
      // Partial file deleted below.
    }
    if (path != null) {
      final file = File(path);
      if (file.existsSync()) await file.delete();
    }
  }

  Future<void> _refreshNotes() async {
    final notes = await _store.loadAll();
    if (!mounted) return;
    setState(() => _notes = notes);
  }

  Future<void> _updateNote(RecordingNote updated) async {
    await _store.saveNote(updated);
    if (!mounted) return;
    setState(() {
      _notes = [
        for (final n in _notes) n.id == updated.id ? updated : n,
      ];
    });
  }

  Future<void> _deleteNote(RecordingNote note) async {
    if (_playingPath == note.file.path) {
      await _player.stop();
      _playingPath = null;
      _playing = false;
      _playingPosition = Duration.zero;
    }
    await _store.deleteNote(note);
    await _refreshNotes();
  }

  Future<void> _transcribeNoteInBackground(RecordingNote note) async {
    await _updateNote(
      note.copyWith(
        status: TranscriptionStatus.transcribing,
        clearError: true,
      ),
    );
    try {
      final result = await _transcriptionService.transcribeAndSummarize(
        audioFile: note.file,
        settings: _settings,
        template: _settings.defaultTemplate,
        onStageChanged: (stage) {
          final current = _notes.where((n) => n.id == note.id).firstOrNull;
          if (current != null) {
            unawaited(_updateNote(current.copyWith(status: stage)));
          }
        },
      );
      final latest = _notes.where((n) => n.id == note.id).firstOrNull ?? note;
      final isDefault =
          latest.title == RecordingNote.defaultTitleFor(latest.createdAt);
      await _updateNote(
        latest.copyWith(
          title: (isDefault && result.suggestedTitle != null)
              ? result.suggestedTitle
              : latest.title,
          transcript: result.transcript,
          segments: result.segments,
          summary: result.summary,
          status: TranscriptionStatus.ready,
          clearError: true,
        ),
      );
    } catch (error) {
      final latest = _notes.where((n) => n.id == note.id).firstOrNull ?? note;
      await _updateNote(
        latest.copyWith(
          status: TranscriptionStatus.error,
          errorMessage: error.toString(),
        ),
      );
    }
  }

  Future<void> _togglePlay(RecordingNote note) async {
    final path = note.file.path;
    try {
      if (_playingPath == path && _playing) {
        await _player.pause();
        return;
      }
      if (_playingPath != path) {
        await _player.setAudioSource(AudioSource.file(path));
        _playingPath = path;
        _playingPosition = Duration.zero;
      }
      await _player.play();
    } catch (error) {
      _setMessage('Playback failed: $error');
    }
  }

  Future<void> _openDetail(RecordingNote note) async {
    if (_playing) {
      await _player.pause();
    }
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (context) => NoteDetailScreen(
          note: note,
          settings: _settings,
          transcriptionService: _transcriptionService,
          onNoteUpdated: _updateNote,
          onDelete: _deleteNote,
          onOpenSettings: _openSettings,
        ),
      ),
    );
    await _refreshNotes();
  }

  Future<AppSettings?> _openSettings() async {
    final result = await Navigator.push<AppSettings>(
      context,
      MaterialPageRoute(
        builder: (context) => SettingsScreen(
          initialSettings: _settings,
          onSave: (updated) async {
            await _store.saveSettings(updated);
            if (mounted) setState(() => _settings = updated);
          },
          onThemeModeChanged: widget.onThemeModeChanged,
          onCreateSample: kDebugMode ? _createSampleAndRefresh : null,
        ),
      ),
    );
    return result ?? _settings;
  }

  Future<void> _createSampleAndRefresh() async {
    await _store.createSampleRecording();
    await _refreshNotes();
  }

  void _openGlassesSheet() {
    unawaited(
      showGlassesConnectionSheet(
        context: context,
        registration: _registration,
        deviceAvailable: _deviceAvailable,
        busy: _busy,
        lastMessage: _message,
        onConnect: _connect,
      ),
    );
  }

  void _setMessage(String message) {
    if (!mounted) return;
    setState(() => _message = message);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String _describeRegistrationError(Object error) {
    if (error is PlatformException && error.code == 'unauthorized') {
      return 'Meta rejected this app. Set mwdatApplicationId and '
          'mwdatClientToken in android/local.properties from Meta Wearables '
          'Developer Center (or 0 for Developer Mode).';
    }
    if (error is PlatformException) return error.message ?? error.code;
    return error.toString();
  }

  List<RecordingNote> get _filteredNotes {
    final query = _searchQuery.trim().toLowerCase();
    return _notes.where((note) {
      if (_filter == _LibraryFilter.transcribed && !note.hasTranscript) {
        return false;
      }
      if (_filter == _LibraryFilter.audioOnly && note.hasTranscript) {
        return false;
      }
      if (query.isEmpty) return true;
      return note.title.toLowerCase().contains(query) ||
          (note.transcript?.toLowerCase().contains(query) ?? false) ||
          (note.summary?.overview.toLowerCase().contains(query) ?? false) ||
          note.userNotes.toLowerCase().contains(query);
    }).toList();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _searchController.dispose();
    final audio = _audioSub;
    final writer = _writer;
    final wasRecording = _recording;
    _audioSub = null;
    _writer = null;
    _recording = false;
    unawaited(audio?.cancel());
    unawaited(writer?.close());
    if (wasRecording) {
      unawaited(MetaWearablesDat.stopStreamSession(null));
    }
    if (_keepAliveArmed) {
      _keepAliveArmed = false;
      unawaited(_keepAlive.disarm());
    }
    unawaited(_registrationSub?.cancel());
    unawaited(_deviceSub?.cancel());
    unawaited(_sessionSub?.cancel());
    unawaited(_sessionErrorSub?.cancel());
    unawaited(_linkSub?.cancel());
    unawaited(_playerSub?.cancel());
    unawaited(_positionSub?.cancel());
    unawaited(_player.dispose());
    if (_ownsTranscriptionService) {
      _transcriptionService.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    if (_recording) {
      return Scaffold(
        body: LiveRecordingStudio(
          elapsed: _elapsed,
          levels: List<double>.unmodifiable(_liveLevels),
          bytesCaptured: _capturedBytes,
          stopping: _stopping,
          willAutoTranscribe:
              _settings.autoTranscribe && _settings.isConfigured,
          onStop: () => _stop(),
        ),
      );
    }

    final filtered = _filteredNotes;
    final playingNote = _playingPath == null
        ? null
        : _notes.where((n) => n.file.path == _playingPath).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 18,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: p.recordRed,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 9),
            const Text('RayNote'),
          ],
        ),
        actions: [
          GlassesStatusPill(
            registration: _registration,
            deviceAvailable: _deviceAvailable,
            onTap: _openGlassesSheet,
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'Settings',
            onPressed: _openSettings,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(Icons.tune_rounded, size: 22, color: p.textSecondary),
                if (!_settings.isConfigured)
                  Positioned(
                    right: -1,
                    top: -1,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: p.amber,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (_message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
                decoration: BoxDecoration(
                  color: p.errorBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.errorBorder),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: p.errorText,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _message!,
                        style: TextStyle(
                          color: p.errorText,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _message = null),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: p.errorText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: _notes.isEmpty
                ? _buildEmptyLibrary(context, p)
                : _buildLibraryList(p, filtered),
          ),
          if (playingNote != null && _playing)
            _buildMiniPlayer(p, playingNote),
          _buildRecordDock(p),
        ],
      ),
    );
  }

  Widget _buildEmptyLibrary(BuildContext context, AppPalette p) {
    final registered = _registration == RegistrationState.registered;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 20),
      children: [
        const SizedBox(height: 6),
        Center(
          child: Container(
            width: 82,
            height: 82,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.surface,
              border: Border.all(color: p.borderSubtle),
              boxShadow: [
                BoxShadow(
                  color: p.recordRed.withValues(alpha: 0.08),
                  blurRadius: 32,
                  spreadRadius: 4,
                ),
              ],
            ),
            alignment: Alignment.center,
            child: GlassesGlyph(size: 32, color: p.textPrimary),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Your Ray-Ban Meta,\nas an AI voice note.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            height: 1.18,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Capture hands-free audio straight from your glasses, then turn every conversation into a clean transcript and summary.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: p.textSecondary,
            fontSize: 13.5,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: p.borderSubtle),
          ),
          child: const Column(
            children: [
              _StepRow(
                icon: Icons.mic_none_rounded,
                title: '1. Capture from glasses',
                subtitle: 'Streams 16 kHz WAV from your Ray-Ban Meta mic.',
              ),
              Divider(height: 18),
              _StepRow(
                icon: Icons.auto_awesome_outlined,
                title: '2. Transcribe & summarize',
                subtitle:
                    'Plug in OpenAI, Groq, or Gemini in Settings for instant Plaud-style notes.',
              ),
              Divider(height: 18),
              _StepRow(
                icon: Icons.visibility_outlined,
                title: '3. Transparent recording',
                subtitle:
                    'A notification stays up while recording, including with the phone locked. Ask people nearby first.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (!registered)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed:
                  _busy || _registration == RegistrationState.registering
                  ? null
                  : _connect,
              icon: const Icon(Icons.bluetooth_connected, size: 18),
              label: Text(
                _registration == RegistrationState.registering
                    ? 'Waiting for Meta AI…'
                    : 'Connect Ray-Ban Meta',
              ),
            ),
          ),
        if (!_settings.isConfigured) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _openSettings,
              icon: const Icon(Icons.key_rounded, size: 17),
              label: const Text('Configure AI transcription'),
            ),
          ),
        ],
        if (kDebugMode) ...[
          const SizedBox(height: 10),
          Center(
            child: TextButton.icon(
              onPressed: _createSampleAndRefresh,
              icon: const Icon(Icons.auto_awesome_outlined, size: 16),
              label: const Text('Preview with sample note'),
              style: TextButton.styleFrom(foregroundColor: p.textSecondary),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLibraryList(AppPalette p, List<RecordingNote> filtered) {
    final grouped = <String, List<RecordingNote>>{};
    for (final note in filtered) {
      final group = formatDateGroup(note.createdAt);
      grouped.putIfAbsent(group, () => []).add(note);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        TextField(
          controller: _searchController,
          onChanged: (value) => setState(() => _searchQuery = value),
          decoration: InputDecoration(
            hintText: 'Search notes and transcripts…',
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 20,
              color: p.textTertiary,
            ),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: p.textTertiary,
                    ),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _FilterChip(
              label: 'All (${_notes.length})',
              selected: _filter == _LibraryFilter.all,
              onTap: () => setState(() => _filter = _LibraryFilter.all),
            ),
            const SizedBox(width: 8),
            _FilterChip(
              label: 'Transcribed',
              selected: _filter == _LibraryFilter.transcribed,
              onTap: () => setState(() => _filter = _LibraryFilter.transcribed),
            ),
            const SizedBox(width: 8),
            _FilterChip(
              label: 'Audio only',
              selected: _filter == _LibraryFilter.audioOnly,
              onTap: () => setState(() => _filter = _LibraryFilter.audioOnly),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Column(
              children: [
                Icon(
                  Icons.search_off_rounded,
                  size: 32,
                  color: p.textTertiary,
                ),
                const SizedBox(height: 10),
                Text(
                  'No matching notes',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          for (final entry in grouped.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
              child: Text(
                entry.key,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
            for (final note in entry.value) ...[
              _NoteCard(
                note: note,
                isPlaying: _playingPath == note.file.path && _playing,
                playbackProgress:
                    _playingPath == note.file.path &&
                        note.duration.inMilliseconds > 0
                    ? (_playingPosition.inMilliseconds /
                              note.duration.inMilliseconds)
                          .clamp(0.0, 1.0)
                    : 0.0,
                onTap: () => _openDetail(note),
                onTogglePlay: () => _togglePlay(note),
                onTranscribe: () {
                  if (!_settings.isConfigured) {
                    unawaited(_openSettings());
                  } else {
                    unawaited(_transcribeNoteInBackground(note));
                  }
                },
                onDelete: () => _confirmDeleteFromList(note),
              ),
              const SizedBox(height: 12),
            ],
            const SizedBox(height: 6),
          ],
      ],
    );
  }

  Future<void> _confirmDeleteFromList(RecordingNote note) async {
    final p = context.palette;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete recording?'),
        content: Text(
          'Remove "${note.title}" and its audio file?',
          style: TextStyle(color: p.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Delete', style: TextStyle(color: p.recordRed)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _deleteNote(note);
    }
  }

  Widget _buildMiniPlayer(AppPalette p, RecordingNote note) {
    final totalMs = note.duration.inMilliseconds;
    final progress = totalMs > 0
        ? (_playingPosition.inMilliseconds / totalMs).clamp(0.0, 1.0)
        : 0.0;
    return Material(
      color: p.surfaceHigh,
      child: InkWell(
        onTap: () => _openDetail(note),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(
              value: progress,
              minHeight: 2,
              backgroundColor: p.borderSubtle,
              color: p.recordRed,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.graphic_eq_rounded, size: 18, color: p.recordRed),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      note.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    formatClock(_playingPosition),
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _togglePlay(note),
                    icon: Icon(Icons.pause_rounded, color: p.textPrimary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecordDock(AppPalette p) {
    final locked = _busy || _stopping;
    final ready =
        _registration == RegistrationState.registered && _deviceAvailable;

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        border: Border(top: BorderSide(color: p.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _DockSideButton(
                    icon: Icons.bluetooth_audio_rounded,
                    label: 'Glasses',
                    highlight: ready,
                    onTap: _openGlassesSheet,
                  ),
                  GestureDetector(
                    onTap: locked ? null : _start,
                    child: Opacity(
                      opacity: locked ? 0.5 : 1.0,
                      child: Container(
                        width: 74,
                        height: 74,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: p.recordRed.withValues(alpha: 0.10),
                          border: Border.all(
                            color: p.recordRed.withValues(alpha: 0.85),
                            width: 2.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: p.recordRed.withValues(alpha: 0.22),
                              blurRadius: 18,
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: p.recordRed,
                          ),
                          alignment: Alignment.center,
                          child: _busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(
                                  Icons.mic_rounded,
                                  color: Colors.white,
                                  size: 26,
                                ),
                        ),
                      ),
                    ),
                  ),
                  _DockSideButton(
                    icon: Icons.auto_awesome_outlined,
                    label: _settings.isConfigured
                        ? _settings.provider.label
                        : 'AI Setup',
                    highlight: _settings.isConfigured,
                    onTap: _openSettings,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _busy
                    ? 'Connecting to glasses…'
                    : ready
                        ? 'Tap to record from Ray-Ban Meta'
                        : 'Ray-Ban Meta mic · Ask people nearby before recording',
                style: TextStyle(color: p.textTertiary, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({
    required this.note,
    required this.isPlaying,
    required this.playbackProgress,
    required this.onTap,
    required this.onTogglePlay,
    required this.onTranscribe,
    required this.onDelete,
  });

  final RecordingNote note;
  final bool isPlaying;
  final double playbackProgress;
  final VoidCallback onTap;
  final VoidCallback onTogglePlay;
  final VoidCallback onTranscribe;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final snippet = note.previewSnippet;
    final openActions =
        note.summary?.actionItems.where((a) => !a.completed).length ?? 0;

    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        onLongPress: onDelete,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isPlaying
                  ? p.recordRed.withValues(alpha: 0.55)
                  : p.borderSubtle,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          note.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Text(
                              formatShortDateTime(note.createdAt),
                              style: TextStyle(
                                color: p.textTertiary,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text('·', style: TextStyle(color: p.textTertiary)),
                            const SizedBox(width: 6),
                            Text(
                              formatClock(note.duration),
                              style: TextStyle(
                                color: p.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Material(
                    color: isPlaying ? p.recordRed : p.surfaceHigh,
                    shape: const CircleBorder(),
                    child: InkWell(
                      onTap: onTogglePlay,
                      customBorder: const CircleBorder(),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 22,
                          color: isPlaying ? Colors.white : p.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (snippet != null)
                Text(
                  snippet,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 13.5,
                    height: 1.45,
                  ),
                )
              else
                MiniWaveformPreview(
                  bars: note.waveform,
                  height: 22,
                  progress: playbackProgress,
                  isPlaying: isPlaying,
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _StatusTag(note: note),
                  if (openActions > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceHigh,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$openActions ${openActions == 1 ? 'task' : 'tasks'}',
                        style: TextStyle(
                          color: p.textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (!note.hasTranscript && !note.isProcessing)
                    GestureDetector(
                      onTap: onTranscribe,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.auto_awesome_outlined,
                            size: 14,
                            color: p.textPrimary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Transcribe',
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: p.textTertiary,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.note});
  final RecordingNote note;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (note.isProcessing) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: p.amber.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 10,
              height: 10,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: p.amber,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              note.status == TranscriptionStatus.transcribing
                  ? 'Transcribing…'
                  : 'Summarizing…',
              style: TextStyle(
                color: p.amber,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    final (label, color) = note.hasSummary
        ? ('Summary ready', p.emerald)
        : note.hasTranscript
        ? ('Transcribed', p.sky)
        : note.status == TranscriptionStatus.error
        ? ('Retry AI', p.recordRed)
        : ('Audio only', p.textTertiary);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: selected ? p.accent : p.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? p.accent : p.borderSubtle),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? p.accentInk : p.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _DockSideButton extends StatelessWidget {
  const _DockSideButton({
    required this.icon,
    required this.label,
    required this.highlight,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool highlight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      width: 76,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 22,
                color: highlight ? p.textPrimary : p.textSecondary,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: highlight ? p.textSecondary : p.textTertiary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: p.surfaceHigh,
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 18, color: p.textPrimary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: p.textSecondary,
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

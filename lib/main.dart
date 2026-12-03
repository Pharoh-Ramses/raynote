import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_meta_wearables_dat/flutter_meta_wearables_dat.dart';
import 'package:glasses_recorder/wav_writer.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AppLinks();
  runApp(const GlassesRecorderApp());
}

class GlassesRecorderApp extends StatelessWidget {
  const GlassesRecorderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Glasses Recorder',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB00020),
          brightness: Brightness.dark,
        ),
      ),
      home: const RecorderPage(),
    );
  }
}

class RecorderPage extends StatefulWidget {
  const RecorderPage({super.key});

  @override
  State<RecorderPage> createState() => _RecorderPageState();
}

class _Recording {
  _Recording(this.file, this.bytes);

  final File file;
  final int bytes;

  String get name => file.uri.pathSegments.last;

  Duration get duration {
    final pcm = bytes - wavHeaderBytes;
    if (pcm <= 0) return Duration.zero;
    final samples = pcm ~/ (wavChannels * (wavBitsPerSample ~/ 8));
    return Duration(microseconds: (samples * 1000000) ~/ wavSampleRate);
  }
}

class _RecorderPageState extends State<RecorderPage> {
  final AudioPlayer _player = AudioPlayer();
  final AppLinks _links = AppLinks();

  StreamSubscription<RegistrationState>? _registrationSub;
  StreamSubscription<bool>? _deviceSub;
  StreamSubscription<StreamSessionState>? _sessionSub;
  StreamSubscription<StreamSessionError>? _sessionErrorSub;
  StreamSubscription<Uri>? _linkSub;
  StreamSubscription<PlayerState>? _playerSub;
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
  List<_Recording> _recordings = [];
  String? _playingPath;
  bool _playing = false;
  BackgroundWavWriter? _writer;

  @override
  void initState() {
    super.initState();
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
      if (state == StreamSessionState.stopped &&
          (_recording || _writer != null)) {
        unawaited(_stop(sessionAlreadyStopped: true));
      }
    });
    _sessionErrorSub = MetaWearablesDat.streamSessionErrorStream().listen((
      error,
    ) {
      if (error.code == 'stoppedForBackground') return;
      _setMessage(error.message);
    });
    _linkSub = _links.uriLinkStream.listen((uri) {
      unawaited(_handleLink(uri));
    });
    _playerSub = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() => _playing = state.playing);
      if (state.processingState == ProcessingState.completed) {
        unawaited(_player.stop());
      }
    });
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    await _refreshRecordings();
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
            ? 'Glasses registered.'
            : 'Returned from Meta AI.';
      });
    } on PlatformException catch (error) {
      _setMessage(error.message ?? error.code);
    }
  }

  Future<void> _connect() async {
    if (_busy || _recording) return;
    setState(() {
      _busy = true;
      _message = 'Opening Meta AI to register these glasses…';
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

      final directory = await getApplicationDocumentsDirectory();
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      path = '${directory.path}/glasses-$stamp.wav';
      writer = await BackgroundWavWriter.start(path);
      audio = MetaWearablesDat.audioFramesStream().listen(
        writer.add,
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
    _recording = false;
    final audio = _audioSub;
    final writer = _writer;
    _audioSub = null;
    _writer = null;
    _startedAt = null;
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
    _stopping = false;
    if (mounted) setState(() {});
    await _refreshRecordings();
  }

  Future<void> _failStart(
    StreamSubscription<Uint8List>? audio,
    BackgroundWavWriter? writer,
    String? path,
  ) async {
    if (writer != null && _writer == writer) {
      _writer = null;
      _audioSub = null;
    }
    await _discardCapture(audio, writer, path);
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
      // close() failed; the partial file is deleted by the caller.
    }
    if (path != null) {
      final file = File(path);
      if (file.existsSync()) await file.delete();
    }
  }

  Future<void> _refreshRecordings() async {
    final directory = await getApplicationDocumentsDirectory();
    final files =
        directory
            .listSync()
            .whereType<File>()
            .where((file) => file.path.toLowerCase().endsWith('.wav'))
            .toList()
          ..sort(
            (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
          );
    if (!mounted) return;
    setState(() {
      _recordings = [
        for (final file in files) _Recording(file, file.lengthSync()),
      ];
    });
  }

  Future<void> _togglePlay(_Recording recording) async {
    final path = recording.file.path;
    try {
      if (_playingPath == path && _playing) {
        await _player.pause();
        return;
      }
      if (_playingPath != path) {
        await _player.setAudioSource(AudioSource.file(path));
        _playingPath = path;
      }
      await _player.play();
    } catch (error) {
      _setMessage('Playback failed: $error');
    }
  }

  Future<void> _confirmDelete(_Recording recording) async {
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete recording?'),
          content: Text(recording.name),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (delete != true) return;
    if (_playingPath == recording.file.path) {
      await _player.stop();
      _playingPath = null;
    }
    await recording.file.delete();
    await _refreshRecordings();
  }

  void _setMessage(String message) {
    if (!mounted) return;
    setState(() => _message = message);
  }

  String _describeRegistrationError(Object error) {
    if (error is PlatformException && error.code == 'unauthorized') {
      return 'Meta rejected this app. Set mwdatApplicationId in '
          'android/gradle.properties to the Wearables Developer Center '
          'APPLICATION_ID. Developer Mode uses 0.';
    }
    if (error is PlatformException) return error.message ?? error.code;
    return error.toString();
  }

  String _statusLine() {
    return switch (_registration) {
      null => 'Checking registration…',
      RegistrationState.registered when _deviceAvailable =>
        'Glasses registered. A device is available.',
      RegistrationState.registered =>
        'Glasses registered. Waiting for the glasses.',
      RegistrationState.registering => 'Registration in progress in Meta AI.',
      RegistrationState.available =>
        'Not registered. Connect the glasses in Meta AI.',
      RegistrationState.unavailable => 'Registration is unavailable.',
    };
  }

  String _clock(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$minutes:$seconds';
    return '$minutes:$seconds';
  }

  @override
  void dispose() {
    _timer?.cancel();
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
    unawaited(_registrationSub?.cancel());
    unawaited(_deviceSub?.cancel());
    unawaited(_sessionSub?.cancel());
    unawaited(_sessionErrorSub?.cancel());
    unawaited(_linkSub?.cancel());
    unawaited(_playerSub?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final registered = _registration == RegistrationState.registered;
    final locked = _busy || _stopping;
    return Scaffold(
      appBar: AppBar(title: const Text('Glasses Recorder')),
      body: Column(
        children: [
          if (_recording)
            const Material(
              color: Color(0xFFB00020),
              child: SizedBox(
                width: double.infinity,
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: Text(
                    '● Recording',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(_statusLine()),
                if (_message != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _message!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Ask people nearby before you record. ● Recording stays '
                  'on screen the whole time audio is captured.',
                ),
                const SizedBox(height: 16),
                if (!registered)
                  FilledButton(
                    onPressed:
                        locked || _registration == RegistrationState.registering
                        ? null
                        : _connect,
                    child: Text(
                      _registration == RegistrationState.registering
                          ? 'Waiting for Meta AI…'
                          : 'Connect glasses',
                    ),
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 64,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _recording
                          ? const Color(0xFFB00020)
                          : null,
                    ),
                    onPressed: locked
                        ? null
                        : () => _recording ? _stop() : _start(),
                    child: Text(_recording ? 'Stop' : 'Record'),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _clock(_elapsed),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displaySmall,
                ),
                const SizedBox(height: 24),
                Text(
                  'Recordings',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (_recordings.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('No recordings yet.'),
                  ),
                for (final recording in _recordings)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(recording.name),
                    subtitle: Text(_clock(recording.duration)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip:
                              _playingPath == recording.file.path && _playing
                              ? 'Pause'
                              : 'Play',
                          onPressed: () => _togglePlay(recording),
                          icon: Icon(
                            _playingPath == recording.file.path && _playing
                                ? Icons.pause
                                : Icons.play_arrow,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Delete',
                          onPressed: () => _confirmDelete(recording),
                          icon: const Icon(Icons.delete),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/services.dart';
import 'package:flutter_meta_wearables_dat/flutter_meta_wearables_dat.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glasses_recorder/services/recording_keep_alive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MethodChannel channel;
  late _FakeDat dat;
  late List<MethodCall> nativeCalls;

  setUp(() {
    channel = const MethodChannel(recordingKeepAliveChannelName);
    dat = _FakeDat();
    nativeCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          nativeCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('notification names the recording channel and status icon', () {
    expect(recordingNotification.channelId, 'com.ramses.raynote.recording');
    expect(recordingNotification.iconResourceName, 'ic_stat_recording');
    expect(recordingNotification.title, isNotEmpty);
  });

  test('arm enables the DAT keep-alive before attaching Stop', () async {
    final keepAlive = RecordingKeepAlive(dat: dat, channel: channel);

    await keepAlive.arm();

    expect(dat.events, ['enable:${recordingNotification.channelId}']);
    expect(nativeCalls.map((call) => call.method), ['attachStopAction']);
    expect(nativeCalls.single.arguments, recordingNotification.toMap());
  });

  test('arm does not attach Stop when the keep-alive fails to start', () async {
    dat.enableError = StateError('foreground service denied');
    final keepAlive = RecordingKeepAlive(dat: dat, channel: channel);

    await expectLater(keepAlive.arm(), throwsStateError);

    expect(nativeCalls, isEmpty);
  });

  test('arm keeps the service when the Stop action cannot be attached', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'notify');
        });
    final keepAlive = RecordingKeepAlive(dat: dat, channel: channel);

    await keepAlive.arm();

    expect(dat.events, ['enable:${recordingNotification.channelId}']);
  });

  test('disarm clears Stop and then stops the service', () async {
    final keepAlive = RecordingKeepAlive(dat: dat, channel: channel);

    await keepAlive.disarm();

    expect(nativeCalls.map((call) => call.method), ['clearStopAction']);
    expect(dat.events, ['disable']);
  });

  test('disarm still stops the service when clearing Stop fails', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'clear');
        });
    final keepAlive = RecordingKeepAlive(dat: dat, channel: channel);

    await keepAlive.disarm();

    expect(dat.events, ['disable']);
  });

  test('notification Stop reaches the listener', () async {
    final keepAlive = RecordingKeepAlive(dat: dat, channel: channel);
    var stops = 0;
    keepAlive.listenForStop(() => stops++);

    final codec = const StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          recordingKeepAliveChannelName,
          codec.encodeMethodCall(const MethodCall('stop')),
          (_) {},
        );

    expect(stops, 1);
  });
}

class _FakeDat extends DatKeepAlive {
  final events = <String>[];
  Object? enableError;

  @override
  Future<void> enable(BackgroundNotification notification) async {
    events.add('enable:${notification.channelId}');
    final error = enableError;
    if (error != null) throw error;
  }

  @override
  Future<void> disable() async {
    events.add('disable');
  }
}

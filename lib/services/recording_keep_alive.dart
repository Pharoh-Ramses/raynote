import 'package:flutter/services.dart';
import 'package:flutter_meta_wearables_dat/flutter_meta_wearables_dat.dart';

/// Channel the Android notification Stop action uses to reach Dart.
const String recordingKeepAliveChannelName = 'com.ramses.raynote/recording';

/// Ongoing notification for the DAT foreground service while a note records.
///
/// The plugin owns the service. These fields are also sent to Android so the
/// Stop action can be added to that same notification.
const BackgroundNotification recordingNotification = BackgroundNotification(
  title: 'RayNote is recording',
  text: 'Glasses audio continues while the phone is locked.',
  channelId: 'com.ramses.raynote.recording',
  channelName: 'Recording',
  iconResourceName: 'ic_stat_recording',
);

/// Starts and stops the Meta DAT background keep-alive for one recording.
///
/// DAT audio is the glasses microphone on the Wearables stream, not the phone
/// mic and not Bluetooth SCO/HFP. The plugin stops that stream on the first
/// real background transition (home button or screen lock) unless
/// [MetaWearablesDat.enableBackgroundStreaming] ran while the app was still
/// in the foreground. On Android that starts a `connectedDevice` foreground
/// service and a partial wake lock for the length of the recording. Meta's
/// contract does not use a `microphone` service type for this path.
class RecordingKeepAlive {
  RecordingKeepAlive({DatKeepAlive? dat, MethodChannel? channel})
    : _dat = dat ?? const PluginDatKeepAlive(),
      _channel = channel ?? const MethodChannel(recordingKeepAliveChannelName);

  final DatKeepAlive _dat;
  final MethodChannel _channel;

  /// Receives the notification Stop action. Replaces any previous listener.
  void listenForStop(void Function() onStop) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stop') onStop();
    });
  }

  /// Enables the keep-alive, then adds Stop to the service notification.
  ///
  /// Call this before [MetaWearablesDat.startStreamSession] and only while
  /// the app is in the foreground. A failure to attach Stop does not undo
  /// the service: the in-app stop button still ends the recording.
  Future<void> arm() async {
    await _dat.enable(recordingNotification);
    try {
      await _channel.invokeMethod<void>(
        'attachStopAction',
        recordingNotification.toMap(),
      );
    } on PlatformException {
      // Service is up. Stop remains available in the app.
    } on MissingPluginException {
      // Same as above, on a host that has not registered the channel yet.
    }
  }

  /// Drops the Stop action and stops the foreground service.
  ///
  /// Safe when background streaming was never enabled. The service stop is
  /// not skipped if clearing the action fails.
  Future<void> disarm() async {
    try {
      await _channel.invokeMethod<void>('clearStopAction');
    } on PlatformException {
      // The service stop removes the notification.
    } on MissingPluginException {
      // Nothing native to clear.
    }
    await _dat.disable();
  }
}

/// Android/iOS keep-alive behind [RecordingKeepAlive], so tests can fake it.
abstract class DatKeepAlive {
  const DatKeepAlive();

  Future<void> enable(BackgroundNotification notification);
  Future<void> disable();
}

class PluginDatKeepAlive extends DatKeepAlive {
  const PluginDatKeepAlive();

  @override
  Future<void> enable(BackgroundNotification notification) {
    return MetaWearablesDat.enableBackgroundStreaming(
      androidNotification: notification,
    );
  }

  @override
  Future<void> disable() {
    return MetaWearablesDat.disableBackgroundStreaming();
  }
}

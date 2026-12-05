import 'package:flutter_meta_wearables_dat/flutter_meta_wearables_dat.dart';

/// Decides when a session-state event should end an in-progress recording.
///
/// On Android, `Stream.state` is a `StateFlow` whose initial value is
/// `STOPPED`. The DAT plugin collects that flow when it attaches the stream,
/// which is before `Stream.start()`. The first event on
/// [MetaWearablesDat.streamSessionStateStream] during a start is therefore
/// the idle value, not a session that just ended.
///
/// Treating that replay as a stop cancels the capture the Record button just
/// began and leaves the glasses stream running. The next tap finds the live
/// stream and only then shows the recording UI.
class StreamSessionStopGate {
  bool _sawNonStopped = false;

  /// True only for a `stopped` event that follows a non-stopped state.
  bool shouldEndRecording(StreamSessionState state) {
    if (state != StreamSessionState.stopped) {
      _sawNonStopped = true;
      return false;
    }
    if (!_sawNonStopped) return false;
    _sawNonStopped = false;
    return true;
  }
}

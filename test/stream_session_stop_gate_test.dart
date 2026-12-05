import 'package:flutter_meta_wearables_dat/flutter_meta_wearables_dat.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glasses_recorder/services/stream_session_stop_gate.dart';

void main() {
  test('the STOPPED replayed before start does not end the recording', () {
    final gate = StreamSessionStopGate();

    // Plugin subscribes before Stream.start(), so StateFlow replays STOPPED.
    expect(gate.shouldEndRecording(StreamSessionState.stopped), isFalse);
    expect(gate.shouldEndRecording(StreamSessionState.starting), isFalse);
    expect(gate.shouldEndRecording(StreamSessionState.streaming), isFalse);

    // A later real stop still ends the take.
    expect(gate.shouldEndRecording(StreamSessionState.stopped), isTrue);
    // The next start replays idle STOPPED again. That is not a second stop.
    expect(gate.shouldEndRecording(StreamSessionState.stopped), isFalse);
  });

  test('pause and an in-progress stopping state are not the end', () {
    final gate = StreamSessionStopGate();

    expect(gate.shouldEndRecording(StreamSessionState.paused), isFalse);
    expect(gate.shouldEndRecording(StreamSessionState.streaming), isFalse);
    expect(gate.shouldEndRecording(StreamSessionState.stopping), isFalse);
    expect(gate.shouldEndRecording(StreamSessionState.stopped), isTrue);
  });

  test(
    'repeated idle STOPPED events stay ignored until the session leaves it',
    () {
      final gate = StreamSessionStopGate();

      expect(gate.shouldEndRecording(StreamSessionState.stopped), isFalse);
      expect(gate.shouldEndRecording(StreamSessionState.stopped), isFalse);
      expect(
        gate.shouldEndRecording(StreamSessionState.waitingForDevice),
        isFalse,
      );
      expect(gate.shouldEndRecording(StreamSessionState.stopped), isTrue);
    },
  );
}

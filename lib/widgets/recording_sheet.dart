import 'package:glasses_recorder/theme.dart';
import 'package:glasses_recorder/widgets/glasses_status_pill.dart';
import 'package:glasses_recorder/widgets/waveform_view.dart';
import 'package:material_ui/material_ui.dart';

/// Full-focus live recording view that keeps the ethical ● Recording banner
/// unmistakably visible while capturing audio from the Ray-Ban Meta glasses.
class LiveRecordingStudio extends StatefulWidget {
  const LiveRecordingStudio({
    super.key,
    required this.elapsed,
    required this.levels,
    required this.bytesCaptured,
    required this.stopping,
    required this.willAutoTranscribe,
    required this.onStop,
  });

  final Duration elapsed;
  final List<double> levels;
  final int bytesCaptured;
  final bool stopping;
  final bool willAutoTranscribe;
  final VoidCallback onStop;

  @override
  State<LiveRecordingStudio> createState() => _LiveRecordingStudioState();
}

class _LiveRecordingStudioState extends State<LiveRecordingStudio>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        // Unmistakable ethical recording bar (never silent / never hidden)
        Material(
          color: p.recordRedDeep,
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedBuilder(
                      animation: _pulse,
                      builder: (context, _) {
                        return Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(
                              alpha: 0.45 + 0.55 * _pulse.value,
                            ),
                            shape: BoxShape.circle,
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      '● Recording',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlassesGlyph(size: 16, color: p.textSecondary),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Glasses mic active · Let people nearby know',
                          style: TextStyle(
                            color: p.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Text(
                  formatClock(widget.elapsed),
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 64,
                    fontWeight: FontWeight.w300,
                    letterSpacing: -2.0,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const _MetaChip(label: '16 kHz · PCM16'),
                    const SizedBox(width: 8),
                    _MetaChip(label: formatFileSize(widget.bytesCaptured)),
                  ],
                ),
                const SizedBox(height: 36),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.borderSubtle),
                  ),
                  child: LiveWaveformView(levels: widget.levels, height: 92),
                ),
                const Spacer(),
                if (widget.willAutoTranscribe)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Text(
                      'Will transcribe & summarize automatically on stop',
                      style: TextStyle(color: p.textTertiary, fontSize: 12.5),
                    ),
                  ),
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, child) {
                    return Container(
                      width: 92,
                      height: 92,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: p.recordRed.withValues(
                          alpha: 0.12 + 0.10 * _pulse.value,
                        ),
                        border: Border.all(
                          color: p.recordRed.withValues(alpha: 0.65),
                          width: 2,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: child,
                    );
                  },
                  child: Material(
                    color: p.recordRed,
                    shape: const CircleBorder(),
                    child: InkWell(
                      onTap: widget.stopping ? null : widget.onStop,
                      customBorder: const CircleBorder(),
                      child: SizedBox(
                        width: 68,
                        height: 68,
                        child: Center(
                          child: widget.stopping
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  widget.stopping ? 'Saving WAV…' : 'Tap to stop',
                  style: TextStyle(
                    color: p.textSecondary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (!widget.stopping) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Locking the phone keeps recording. Stop here or from the notification.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.textTertiary, fontSize: 12.5),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: p.surfaceHigh,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: p.textSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

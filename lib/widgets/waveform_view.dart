import 'dart:math' as math;

import 'package:glasses_recorder/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Real-time scrolling amplitude bars shown while capturing from the glasses.
class LiveWaveformView extends StatelessWidget {
  const LiveWaveformView({
    super.key,
    required this.levels,
    this.height = 84,
    this.accentColor,
  });

  final List<double> levels;
  final double height;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _LiveWaveformPainter(
          levels: levels,
          accentColor: accentColor ?? p.recordRed,
          idleColor: p.borderSubtle,
        ),
      ),
    );
  }
}

class _LiveWaveformPainter extends CustomPainter {
  const _LiveWaveformPainter({
    required this.levels,
    required this.accentColor,
    required this.idleColor,
  });

  final List<double> levels;
  final Color accentColor;
  final Color idleColor;

  @override
  void paint(Canvas canvas, Size size) {
    const barCount = 44;
    const gap = 3.5;
    final barWidth = math.max(
      2.0,
      (size.width - gap * (barCount - 1)) / barCount,
    );
    final midY = size.height / 2;

    final linePaint = Paint()
      ..color = idleColor
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), linePaint);

    final activePaint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < barCount; i++) {
      final levelIndex = levels.length - barCount + i;
      final level = (levelIndex >= 0 && levelIndex < levels.length)
          ? levels[levelIndex].clamp(0.06, 1.0)
          : 0.06;
      final barHeight = math.max(4.0, level * (size.height - 6));
      final x = i * (barWidth + gap);
      final recency = (i + 1) / barCount;
      activePaint.color = levelIndex >= 0
          ? Color.lerp(
              accentColor.withValues(alpha: 0.42),
              accentColor,
              recency,
            )!
          : idleColor;

      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x + barWidth / 2, midY),
          width: barWidth,
          height: barHeight,
        ),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(rect, activePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LiveWaveformPainter oldDelegate) {
    return oldDelegate.levels != levels ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.idleColor != idleColor;
  }
}

/// Interactive waveform scrubber backed by PCM peaks extracted from the WAV.
class PlaybackWaveformScrubber extends StatelessWidget {
  const PlaybackWaveformScrubber({
    super.key,
    required this.bars,
    required this.progress,
    required this.onSeekFraction,
    this.height = 58,
    this.isPlaying = false,
  });

  final List<double> bars;
  final double progress;
  final ValueChanged<double> onSeekFraction;
  final double height;
  final bool isPlaying;

  void _handleTouch(Offset localPosition, double width) {
    if (width <= 0) return;
    final fraction = (localPosition.dx / width).clamp(0.0, 1.0);
    onSeekFraction(fraction);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final samples = bars.isNotEmpty
        ? bars
        : List<double>.generate(
            48,
            (i) => 0.2 + 0.45 * (0.5 + 0.5 * math.sin(i * 0.55)),
          );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _handleTouch(d.localPosition, width),
          onHorizontalDragUpdate: (d) => _handleTouch(d.localPosition, width),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: CustomPaint(
              painter: _ScrubberWaveformPainter(
                bars: samples,
                progress: progress.clamp(0.0, 1.0),
                playedColor: isPlaying ? p.recordRed : p.textPrimary,
                unplayedColor: p.border,
                cursorColor: p.textPrimary,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ScrubberWaveformPainter extends CustomPainter {
  const _ScrubberWaveformPainter({
    required this.bars,
    required this.progress,
    required this.playedColor,
    required this.unplayedColor,
    required this.cursorColor,
  });

  final List<double> bars;
  final double progress;
  final Color playedColor;
  final Color unplayedColor;
  final Color cursorColor;

  @override
  void paint(Canvas canvas, Size size) {
    final count = bars.length;
    if (count == 0) return;
    const gap = 2.6;
    final barWidth = math.max(1.8, (size.width - gap * (count - 1)) / count);
    final midY = size.height / 2;
    final playX = progress * size.width;

    final playedPaint = Paint()
      ..color = playedColor
      ..style = PaintingStyle.fill;
    final unplayedPaint = Paint()
      ..color = unplayedColor
      ..style = PaintingStyle.fill;

    for (var i = 0; i < count; i++) {
      final level = bars[i].clamp(0.08, 1.0);
      final barHeight = math.max(4.0, level * (size.height - 8));
      final x = i * (barWidth + gap);
      final center = x + barWidth / 2;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(center, midY),
          width: barWidth,
          height: barHeight,
        ),
        Radius.circular(barWidth / 2),
      );
      canvas.drawRRect(rect, center <= playX ? playedPaint : unplayedPaint);
    }

    if (progress > 0 && progress < 1) {
      final cursorPaint = Paint()
        ..color = cursorColor
        ..strokeWidth = 1.6;
      canvas.drawLine(
        Offset(playX, 2),
        Offset(playX, size.height - 2),
        cursorPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScrubberWaveformPainter oldDelegate) {
    return oldDelegate.bars != bars ||
        oldDelegate.progress != progress ||
        oldDelegate.playedColor != playedColor ||
        oldDelegate.unplayedColor != unplayedColor ||
        oldDelegate.cursorColor != cursorColor;
  }
}

/// Compact decorative waveform strip used on untranscribed note cards.
class MiniWaveformPreview extends StatelessWidget {
  const MiniWaveformPreview({
    super.key,
    required this.bars,
    this.height = 24,
    this.progress = 0,
    this.isPlaying = false,
  });

  final List<double> bars;
  final double height;
  final double progress;
  final bool isPlaying;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final downsampled = _downsample(bars, 34);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _ScrubberWaveformPainter(
          bars: downsampled,
          progress: progress,
          playedColor: isPlaying ? p.recordRed : p.textPrimary,
          unplayedColor: p.border,
          cursorColor: p.textPrimary,
        ),
      ),
    );
  }

  List<double> _downsample(List<double> source, int target) {
    if (source.isEmpty) {
      return List<double>.generate(
        target,
        (i) => 0.18 + 0.35 * (0.5 + 0.5 * math.sin(i * 0.7)),
      );
    }
    if (source.length <= target) return source;
    final out = <double>[];
    final step = source.length / target;
    for (var i = 0; i < target; i++) {
      out.add(source[(i * step).floor()]);
    }
    return out;
  }
}

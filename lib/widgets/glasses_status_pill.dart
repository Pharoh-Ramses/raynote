import 'package:flutter_meta_wearables_dat/flutter_meta_wearables_dat.dart';
import 'package:glasses_recorder/theme.dart';
import 'package:material_ui/material_ui.dart';

/// Compact Ray-Ban Meta hardware status pill for the top navigation bar.
class GlassesStatusPill extends StatelessWidget {
  const GlassesStatusPill({
    super.key,
    required this.registration,
    required this.deviceAvailable,
    required this.onTap,
  });

  final RegistrationState? registration;
  final bool deviceAvailable;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (label, dotColor) = switch (registration) {
      null => ('Checking…', p.textTertiary),
      RegistrationState.registered when deviceAvailable => (
        'Glasses ready',
        p.emerald,
      ),
      RegistrationState.registered => ('Waiting…', p.amber),
      RegistrationState.registering => ('Pairing…', p.amber),
      RegistrationState.available => ('Pair glasses', p.sky),
      RegistrationState.unavailable => ('No Meta AI', p.textTertiary),
    };

    return Material(
      color: p.surfaceHigh,
      shape: StadiumBorder(side: BorderSide(color: p.border)),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  boxShadow: [
                    if (dotColor == p.emerald || dotColor == p.amber)
                      BoxShadow(
                        color: dotColor.withValues(alpha: 0.45),
                        blurRadius: 6,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GlassesGlyph(size: 16, color: p.textSecondary),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Minimalist Wayfarer-inspired glasses icon.
class GlassesGlyph extends StatelessWidget {
  const GlassesGlyph({super.key, this.size = 24, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size * 1.45, size * 0.65),
      painter: _GlassesGlyphPainter(color: color ?? context.palette.textPrimary),
    );
  }
}

class _GlassesGlyphPainter extends CustomPainter {
  const _GlassesGlyphPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.height * 0.14).clamp(1.4, 2.6)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final lensW = size.width * 0.39;
    final lensH = size.height * 0.82;
    final top = size.height * 0.1;
    final radius = Radius.circular(size.height * 0.28);

    final leftLens = RRect.fromRectAndCorners(
      Rect.fromLTWH(size.width * 0.04, top, lensW, lensH),
      topLeft: Radius.circular(size.height * 0.14),
      topRight: Radius.circular(size.height * 0.18),
      bottomLeft: radius,
      bottomRight: radius,
    );
    final rightLens = RRect.fromRectAndCorners(
      Rect.fromLTWH(size.width - size.width * 0.04 - lensW, top, lensW, lensH),
      topLeft: Radius.circular(size.height * 0.18),
      topRight: Radius.circular(size.height * 0.14),
      bottomLeft: radius,
      bottomRight: radius,
    );

    canvas.drawRRect(leftLens, stroke);
    canvas.drawRRect(rightLens, stroke);

    final bridgePath = Path()
      ..moveTo(leftLens.right, top + lensH * 0.35)
      ..quadraticBezierTo(
        size.width / 2,
        top + lensH * 0.14,
        rightLens.left,
        top + lensH * 0.35,
      );
    canvas.drawPath(bridgePath, stroke);

    canvas.drawLine(
      Offset(0, top + lensH * 0.22),
      Offset(leftLens.left, top + lensH * 0.22),
      stroke,
    );
    canvas.drawLine(
      Offset(rightLens.right, top + lensH * 0.22),
      Offset(size.width, top + lensH * 0.22),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _GlassesGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Bottom sheet displaying detailed Meta Wearables DAT hardware status.
Future<void> showGlassesConnectionSheet({
  required BuildContext context,
  required RegistrationState? registration,
  required bool deviceAvailable,
  required bool busy,
  required String? lastMessage,
  required VoidCallback onConnect,
}) {
  final registered = registration == RegistrationState.registered;

  return showModalBottomSheet<void>(
    context: context,
    builder: (context) {
      final p = context.palette;
      final (headline, detail, badgeColor) = switch (registration) {
        null => (
          'Checking Meta AI link…',
          'Querying Meta Wearables DAT registration state on this phone.',
          p.textTertiary,
        ),
        RegistrationState.registered when deviceAvailable => (
          'Ray-Ban Meta connected',
          'Your glasses microphone is ready for capture. Audio streams as 16 kHz PCM WAV directly to this device.',
          p.emerald,
        ),
        RegistrationState.registered => (
          'Registered · Waiting for glasses',
          'Put on your Ray-Ban Meta glasses or keep them awake nearby with Bluetooth enabled.',
          p.amber,
        ),
        RegistrationState.registering => (
          'Waiting for Meta AI approval',
          'Finish approving access in the Meta AI app and return here.',
          p.amber,
        ),
        RegistrationState.available => (
          'Ready to pair with Meta AI',
          'Tap Connect glasses below to grant Bluetooth permissions and authorize DAT audio access in Meta AI.',
          p.sky,
        ),
        RegistrationState.unavailable => (
          'Meta AI not detected',
          'Ray-Ban Meta audio capture requires a physical Android phone with the Meta AI app (300.0+) and Developer Mode enabled.',
          p.textTertiary,
        ),
      };

      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: p.surfaceHigh,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.border),
                    ),
                    alignment: Alignment.center,
                    child: GlassesGlyph(size: 22, color: badgeColor),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headline,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Meta Wearables DAT · 16 kHz Mono PCM',
                          style: TextStyle(color: p.textTertiary, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(detail, style: Theme.of(context).textTheme.bodySmall),
              if (lastMessage != null && lastMessage.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.errorBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.errorBorder),
                  ),
                  child: Text(
                    lastMessage,
                    style: TextStyle(
                      color: p.errorText,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              if (!registered)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed:
                        busy || registration == RegistrationState.registering
                        ? null
                        : () {
                            Navigator.pop(context);
                            onConnect();
                          },
                    icon: const Icon(Icons.bluetooth_connected, size: 18),
                    label: Text(
                      registration == RegistrationState.registering
                          ? 'Waiting for Meta AI…'
                          : 'Connect glasses',
                    ),
                  ),
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Done'),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

import 'package:material_ui/material_ui.dart';

/// Interactive mirrored-reflection waveform scrubber matching audiochan.com's
/// signature inline and detail player waveform bar style.
class AudiochanWaveformBar extends StatelessWidget {
  const AudiochanWaveformBar({
    super.key,
    required this.amplitudes,
    required this.progress,
    required this.playedColor,
    required this.unplayedColor,
    this.height = 46,
    this.onSeek,
  });

  final List<double> amplitudes;
  final double progress;
  final Color playedColor;
  final Color unplayedColor;
  final double height;
  final ValueChanged<double>? onSeek;

  void _handleTouch(Offset localPosition, double width) {
    if (onSeek == null || width <= 0) return;
    final fraction = (localPosition.dx / width).clamp(0.0, 1.0);
    onSeek!(fraction);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _handleTouch(d.localPosition, width),
          onHorizontalDragUpdate: (d) => _handleTouch(d.localPosition, width),
          child: Semantics(
            slider: true,
            label: 'Audio-Fortschritt',
            value: '${(progress * 100).round()}%',
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: CustomPaint(
                painter: _MirroredWaveformPainter(
                  amplitudes: amplitudes,
                  progress: progress.clamp(0.0, 1.0),
                  playedColor: playedColor,
                  unplayedColor: unplayedColor,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MirroredWaveformPainter extends CustomPainter {
  const _MirroredWaveformPainter({
    required this.amplitudes,
    required this.progress,
    required this.playedColor,
    required this.unplayedColor,
  });

  final List<double> amplitudes;
  final double progress;
  final Color playedColor;
  final Color unplayedColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (amplitudes.isEmpty || size.width <= 0 || size.height <= 0) return;

    final barCount = amplitudes.length;
    final slotWidth = size.width / barCount;
    final barWidth = (slotWidth * 0.56).clamp(2.0, 4.2);
    final splitY = size.height * 0.66;
    final maxUpper = splitY - 2;
    final maxLower = size.height - splitY - 2;

    final playedPaint = Paint()..color = playedColor;
    final playedReflectPaint = Paint()
      ..color = playedColor.withValues(alpha: 0.36);
    final unplayedPaint = Paint()..color = unplayedColor;
    final unplayedReflectPaint = Paint()
      ..color = unplayedColor.withValues(alpha: 0.38);

    final radius = Radius.circular(barWidth / 2);

    for (var i = 0; i < barCount; i++) {
      final amp = amplitudes[i].clamp(0.12, 1.0);
      final ratio = (i + 0.5) / barCount;
      final isPlayed = ratio <= progress && progress > 0;

      final x = i * slotWidth + (slotWidth - barWidth) / 2;
      final upperH = (amp * maxUpper).clamp(3.0, maxUpper);
      final lowerH = (amp * maxLower).clamp(2.0, maxLower);

      // Upper primary bar
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, splitY - upperH - 1, barWidth, upperH),
          topLeft: radius,
          topRight: radius,
        ),
        isPlayed ? playedPaint : unplayedPaint,
      );

      // Lower subtle reflection bar
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, splitY + 1, barWidth, lowerH),
          bottomLeft: radius,
          bottomRight: radius,
        ),
        isPlayed ? playedReflectPaint : unplayedReflectPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MirroredWaveformPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.playedColor != playedColor ||
        oldDelegate.unplayedColor != unplayedColor ||
        oldDelegate.amplitudes != amplitudes;
  }
}

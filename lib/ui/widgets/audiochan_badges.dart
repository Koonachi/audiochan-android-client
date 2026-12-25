import 'package:material_ui/material_ui.dart';

import '../theme/audiochan_theme.dart';

/// Signature `audiochan` wordmark with italic primary-purple `audio` prefix.
class AudiochanWordmark extends StatelessWidget {
  const AudiochanWordmark({super.key, this.fontSize = 21});

  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
        ),
        children: [
          TextSpan(
            text: 'audio',
            style: TextStyle(
              color: tokens.primary,
              fontStyle: FontStyle.italic,
            ),
          ),
          TextSpan(
            text: 'chan',
            style: TextStyle(
              color: tokens.contentPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Coral/danger-tinted audience pill (`# F4M`, `# M4F`, `# F4A`).
class AudienceBadge extends StatelessWidget {
  const AudienceBadge({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.danger.withValues(alpha: tokens.isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: tokens.danger.withValues(alpha: 0.30),
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '# ',
            style: TextStyle(
              color: tokens.dangerLight.withValues(alpha: 0.8),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: tokens.dangerLight,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// SFW / 18+ status badge matching audiochan.com (`border-primary/20 bg-primary/10`).
class SafetyBadge extends StatelessWidget {
  const SafetyBadge({super.key, required this.isSfw});

  final bool isSfw;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final tint = isSfw ? tokens.primary : const Color(0xFFEC4899);
    final labelColor = isSfw ? tokens.primaryLight : const Color(0xFFF472B6);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: tokens.isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: tint.withValues(alpha: 0.30),
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '# ',
            style: TextStyle(
              color: labelColor.withValues(alpha: 0.8),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            isSfw ? 'SFW' : '18+',
            style: TextStyle(
              color: labelColor,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Content tag pill (`# TagName`) with purple `#` prefix.
class AudiochanTagPill extends StatelessWidget {
  const AudiochanTagPill({
    super.key,
    required this.tag,
    this.selected = false,
    this.onTap,
  });

  final String tag;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return Material(
      color: selected
          ? tokens.primary.withValues(alpha: 0.22)
          : tokens.surfaceOverlay,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: selected ? tokens.primary : tokens.border,
              width: tokens.borderWidth,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '#',
                style: TextStyle(
                  color: tokens.primary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 3),
              Text(
                tag,
                style: TextStyle(
                  color: selected ? tokens.primaryLight : tokens.contentSecondary,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../data/repositories/audiochan_repository.dart';
import '../theme/audiochan_theme.dart';

/// Settings, Appearance (Theme / High Contrast), and Scraper Diagnostics tab.
class SettingsView extends StatefulWidget {
  const SettingsView({
    super.key,
    required this.themeController,
    required this.repository,
    required this.allowNsfw,
    required this.onToggleNsfw,
  });

  final ThemeController themeController;
  final AudiochanRepository repository;
  final bool allowNsfw;
  final ValueChanged<bool> onToggleNsfw;

  @override
  State<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<SettingsView> {
  bool _refreshingRobots = false;

  Future<void> _refreshRobots() async {
    setState(() => _refreshingRobots = true);
    await widget.repository.refreshRobotsPolicy();
    if (mounted) setState(() => _refreshingRobots = false);
  }

  Future<void> _clearCache() async {
    await widget.repository.clearCache();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Lokaler Scraper-Cache geleert')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final net = widget.repository.networkStats;
    final cache = widget.repository.cacheStats;
    final policy = widget.repository.robotsPolicy;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        Text(
          'Design & Darstellung',
          style: TextStyle(
            color: tokens.contentPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        Material(
          color: tokens.surfaceRaised,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: tokens.border, width: tokens.borderWidth),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Farbschema',
                  style: TextStyle(
                    color: tokens.contentSecondary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in AudiochanThemePreset.values)
                      ChoiceChip(
                        label: Text(preset.label),
                        selected: widget.themeController.preset == preset,
                        selectedColor: tokens.primary.withValues(alpha: 0.24),
                        onSelected: (_) =>
                            widget.themeController.setPreset(preset),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Hoher Kontrast',
                    style: TextStyle(
                      color: tokens.contentPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Verstärkt Rahmen und Kontraste wie auf audiochan.com',
                    style: TextStyle(color: tokens.contentTertiary, fontSize: 12),
                  ),
                  value: widget.themeController.highContrast,
                  activeThumbColor: tokens.primary,
                  onChanged: widget.themeController.setHighContrast,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '18+ Inhalte im Feed anzeigen',
                    style: TextStyle(
                      color: tokens.contentPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    'Standardmäßig auf SFW eingestellt (wie auf der Website)',
                    style: TextStyle(color: tokens.contentTertiary, fontSize: 12),
                  ),
                  value: widget.allowNsfw,
                  activeThumbColor: const Color(0xFFEC4899),
                  onChanged: widget.onToggleNsfw,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Scraper, Caching & robots.txt',
          style: TextStyle(
            color: tokens.contentPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.surfaceRaised,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: tokens.border, width: tokens.borderWidth),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StatRow(
                label: 'robots.txt Status',
                value: policy == null
                    ? 'Noch nicht geladen'
                    : (policy.isFallback ? 'Fallback aktiv' : 'Live geladen'),
              ),
              _StatRow(
                label: 'Rate-Limit / Crawl-Delay',
                value:
                    '${(net.effectiveDelay.inMilliseconds / 1000).toStringAsFixed(2)} s (sequenziell)',
              ),
              _StatRow(
                label: 'Gesendete Requests',
                value: '${net.totalRequests}',
              ),
              _StatRow(
                label: 'Durch robots.txt blockiert',
                value: '${net.blockedByRobots}',
              ),
              _StatRow(
                label: 'Cache-Einträge (RAM)',
                value: '${cache.memoryEntries}',
              ),
              _StatRow(
                label: 'Cache Hits / Misses',
                value: '${cache.hits} / ${cache.misses}',
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _refreshingRobots ? null : _refreshRobots,
                      icon: const Icon(Icons.policy_outlined, size: 18),
                      label: Text(
                        _refreshingRobots
                            ? 'Prüfe…'
                            : 'robots.txt prüfen',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _clearCache,
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Cache leeren'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(color: tokens.contentTertiary, fontSize: 13),
          ),
          Text(
            value,
            style: TextStyle(
              color: tokens.contentPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

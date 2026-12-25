import 'package:material_ui/material_ui.dart';

import '../../data/models/audio_models.dart';
import '../theme/audiochan_theme.dart';
import '../widgets/audiochan_badges.dart';

/// Categories & Tags browser mirroring `https://audiochan.com/tags`,
/// including "Find a format" filter and "Combine tags (0/5)" multi-select CTA.
class TagsBrowserView extends StatefulWidget {
  const TagsBrowserView({
    super.key,
    required this.tags,
    required this.loading,
    required this.onRefresh,
    required this.onSelectSingleTag,
    required this.onSearchCombinedTags,
  });

  final List<TagCategory> tags;
  final bool loading;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onSelectSingleTag;
  final ValueChanged<List<String>> onSearchCombinedTags;

  @override
  State<TagsBrowserView> createState() => _TagsBrowserViewState();
}

class _TagsBrowserViewState extends State<TagsBrowserView> {
  final TextEditingController _filterController = TextEditingController();
  bool _combineMode = false;
  final List<String> _combined = [];

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  void _toggleTag(String name) {
    if (!_combineMode) {
      widget.onSelectSingleTag(name);
      return;
    }
    setState(() {
      if (_combined.contains(name)) {
        _combined.remove(name);
      } else if (_combined.length < 5) {
        _combined.add(name);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final query = _filterController.text.trim().toLowerCase();
    final filtered = widget.tags.where((t) {
      if (query.isEmpty) return true;
      return t.name.toLowerCase().contains(query);
    }).toList();

    final formats = filtered.where((t) => t.isFormat).toList();
    final others = filtered.where((t) => !t.isFormat).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _filterController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Format oder Tag suchen…',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: tokens.contentTertiary,
                    ),
                    suffixIcon: _filterController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _filterController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () {
                  setState(() {
                    _combineMode = !_combineMode;
                    if (!_combineMode) _combined.clear();
                  });
                },
                icon: Icon(
                  _combineMode ? Icons.close_rounded : Icons.merge_type_rounded,
                  size: 18,
                ),
                label: Text(
                  _combineMode ? 'Abbrechen' : 'Kombinieren',
                  style: const TextStyle(fontSize: 12.5),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor:
                      _combineMode ? tokens.dangerLight : tokens.primaryLight,
                  side: BorderSide(
                    color: _combineMode ? tokens.danger : tokens.primary,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (widget.loading)
          LinearProgressIndicator(
            minHeight: 2,
            color: tokens.primary,
            backgroundColor: tokens.border,
          ),
        Expanded(
          child: RefreshIndicator(
            color: tokens.primary,
            onRefresh: widget.onRefresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (formats.isNotEmpty) ...[
                  Text(
                    'FORMATS',
                    style: TextStyle(
                      color: tokens.contentTertiary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final tag in formats)
                        AudiochanTagPill(
                          tag: tag.name,
                          selected: _combined.contains(tag.name),
                          onTap: () => _toggleTag(tag.name),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],
                if (others.isNotEmpty) ...[
                  Text(
                    'KATEGORIEN & TAGS',
                    style: TextStyle(
                      color: tokens.contentTertiary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final tag in others)
                        AudiochanTagPill(
                          tag: tag.name,
                          selected: _combined.contains(tag.name),
                          onTap: () => _toggleTag(tag.name),
                        ),
                    ],
                  ),
                ],
                if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text(
                        'Keine passenden Tags gefunden.',
                        style: TextStyle(color: tokens.contentTertiary),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_combineMode)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: BoxDecoration(
              color: tokens.surfaceOverlay,
              border: Border(top: BorderSide(color: tokens.borderStrong)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _combined.isEmpty
                        ? 'Wähle bis zu 5 Tags zum Kombinieren (${_combined.length}/5)'
                        : '${_combined.length}/5 gewählt: ${_combined.map((t) => '#$t').join(' ')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.contentSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _combined.isEmpty
                      ? null
                      : () {
                          final picked = List<String>.from(_combined);
                          setState(() {
                            _combineMode = false;
                            _combined.clear();
                          });
                          widget.onSearchCombinedTags(picked);
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.primaryButton,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Suchen'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

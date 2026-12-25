import 'package:material_ui/material_ui.dart';

import '../../core/errors/scraper_exceptions.dart';
import '../../data/models/audio_models.dart';
import '../../data/repositories/audiochan_repository.dart';
import '../../services/audio_player_service.dart';
import '../../services/library_service.dart';
import '../theme/audiochan_theme.dart';
import '../widgets/audio_feed_card.dart';
import '../widgets/audiochan_badges.dart';
import '../widgets/persistent_mini_player.dart';
import '../widgets/playlist_picker_sheet.dart';
import 'audio_detail_screen.dart';
import 'in_app_browser_screen.dart';
import 'library_view.dart';
import 'settings_sheet.dart';
import 'tags_browser_view.dart';

/// Root mobile client shell combining Feed, Tags, Search, Library (Favorites,
/// Playlists, Offline Downloads), Settings, and the persistent Mini-Audio-Player.
class HomeShellScreen extends StatefulWidget {
  const HomeShellScreen({
    super.key,
    required this.repository,
    required this.player,
    required this.library,
    required this.themeController,
  });

  final AudiochanRepository repository;
  final AudioPlayerService player;
  final LibraryService library;
  final ThemeController themeController;

  @override
  State<HomeShellScreen> createState() => _HomeShellScreenState();
}

class _HomeShellScreenState extends State<HomeShellScreen> {
  static const List<String> _audienceOptions = [
    'F4M',
    'F4F',
    'F4A',
    'M4F',
    'M4M',
    'M4A',
    'A4A',
    'F4NB',
    'M4NB',
  ];

  int _navIndex = 0; // 0: Feed, 1: Tags, 2: Search, 3: Library, 4: Settings
  FeedFilter _filter = const FeedFilter();
  bool _showFilterRow = true;

  List<AudioItem> _feedItems = [];
  DataOrigin? _feedOrigin;
  String? _feedWarning;
  ScraperException? _feedError;
  bool _loadingFeed = true;

  List<TagCategory> _tags = [];
  bool _loadingTags = false;

  Set<String> _favoriteIds = {};
  final Map<String, AudioItem> _knownItemsById = {};

  final TextEditingController _heroSearchController = TextEditingController();
  final TextEditingController _searchTabController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _initLoad();
  }

  @override
  void dispose() {
    _heroSearchController.dispose();
    _searchTabController.dispose();
    super.dispose();
  }

  Future<void> _initLoad() async {
    final favs = await widget.repository.getFavoriteIds();
    if (mounted) setState(() => _favoriteIds = favs);
    await Future.wait([
      _loadFeed(forceRefresh: false),
      _loadTags(forceRefresh: false),
    ]);
  }

  Future<void> _loadFeed({required bool forceRefresh}) async {
    setState(() {
      _loadingFeed = true;
      _feedError = null;
    });

    try {
      final result = await widget.repository.getFeed(
        _filter,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      for (final item in result.data) {
        _knownItemsById[item.id] = item;
      }
      setState(() {
        _feedItems = result.data;
        _feedOrigin = result.origin;
        _feedWarning = result.warningMessage;
        _loadingFeed = false;
      });
    } on ScraperException catch (err) {
      if (!mounted) return;
      setState(() {
        _feedError = err;
        _loadingFeed = false;
      });
    }
  }

  Future<void> _loadTags({required bool forceRefresh}) async {
    setState(() => _loadingTags = true);
    try {
      final result = await widget.repository.getTags(
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _tags = result.data;
        _loadingTags = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingTags = false);
    }
  }

  void _updateFilter(FeedFilter next, {bool reload = true}) {
    setState(() => _filter = next);
    if (reload) _loadFeed(forceRefresh: false);
  }

  Future<void> _toggleFavorite(String id) async {
    final updated = await widget.repository.toggleFavorite(id);
    if (mounted) setState(() => _favoriteIds = updated);
  }

  void _openAddToPlaylist(AudioItem item) {
    showAddToPlaylistSheet(
      context: context,
      item: item,
      library: widget.library,
    );
  }

  Future<void> _downloadItem(AudioItem item) async {
    if (widget.library.isDownloaded(item.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"${item.title}" ist bereits offline gespeichert'),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    try {
      final entry = await widget.library.downloadAudio(item);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Offline gespeichert: "${item.title}" (${entry.formattedSize})',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } on ScraperException catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(err.userMessage),
          duration: const Duration(seconds: 4),
          action: err is MediaProtectedException
              ? SnackBarAction(
                  label: 'Öffnen',
                  onPressed: () => _openInBrowser(item),
                )
              : null,
        ),
      );
    }
  }

  void _openDetail(AudioItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AudioDetailScreen(
          initialItem: item,
          repository: widget.repository,
          player: widget.player,
          library: widget.library,
          isFavorite: _favoriteIds.contains(item.id),
          onToggleFavorite: _toggleFavorite,
          onTapTag: _applyTagFilter,
          onDownloadItem: _downloadItem,
        ),
      ),
    );
  }

  void _openInBrowser(AudioItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InAppBrowserScreen(
          url: item.pageUrl,
          title: item.title,
          onResolvedAudioStream: (streamUrl) {
            widget.player.playItem(item, overrideUrl: streamUrl);
          },
        ),
      ),
    );
  }

  void _applyTagFilter(String tag) {
    final nextTags = List<String>.from(_filter.selectedTags);
    if (!nextTags.contains(tag)) nextTags.add(tag);
    setState(() => _navIndex = 0);
    _updateFilter(_filter.copyWith(selectedTags: nextTags));
  }

  void _applyCombinedTags(List<String> tags) {
    setState(() => _navIndex = 0);
    _updateFilter(_filter.copyWith(selectedTags: tags));
  }

  void _submitSearch(String raw) {
    _heroSearchController.text = raw;
    _searchTabController.text = raw;
    _updateFilter(_filter.copyWith(query: raw.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 52,
        titleSpacing: 16,
        title: GestureDetector(
          onTap: () {
            setState(() => _navIndex = 0);
            _updateFilter(const FeedFilter());
            _heroSearchController.clear();
            _searchTabController.clear();
          },
          child: const AudiochanWordmark(),
        ),
        actions: [
          IconButton(
            tooltip: tokens.isDark ? 'Hellmodus' : 'Dunkelmodus',
            onPressed: widget.themeController.toggleDarkLight,
            icon: Icon(
              tokens.isDark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              size: 21,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const InAppBrowserScreen(
                      url: 'https://audiochan.com',
                      title: 'audiochan.com',
                    ),
                  ),
                );
              },
              style: FilledButton.styleFrom(
                backgroundColor: tokens.primaryButton,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
                minimumSize: const Size(0, 32),
                shape: const StadiumBorder(),
              ),
              child: const Text(
                'Web',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(color: tokens.border, height: 1),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(
              index: _navIndex,
              children: [
                _buildFeedTab(tokens),
                TagsBrowserView(
                  tags: _tags,
                  loading: _loadingTags,
                  onRefresh: () => _loadTags(forceRefresh: true),
                  onSelectSingleTag: _applyTagFilter,
                  onSearchCombinedTags: _applyCombinedTags,
                ),
                _buildSearchTab(tokens),
                LibraryView(
                  library: widget.library,
                  player: widget.player,
                  favoriteItems: _favoriteIds
                      .map((id) => _knownItemsById[id])
                      .whereType<AudioItem>()
                      .toList(),
                  favoriteIds: _favoriteIds,
                  onOpenDetail: _openDetail,
                  onToggleFavorite: _toggleFavorite,
                  onTapTag: _applyTagFilter,
                  onDownloadItem: _downloadItem,
                  onAddToPlaylist: _openAddToPlaylist,
                ),
                SettingsView(
                  themeController: widget.themeController,
                  repository: widget.repository,
                  allowNsfw: _filter.allowNsfw,
                  onToggleNsfw: (v) =>
                      _updateFilter(_filter.copyWith(allowNsfw: v)),
                ),
              ],
            ),
          ),
          // Persistent Mini-Audio-Player stays mounted across all tabs!
          PersistentMiniPlayer(
            player: widget.player,
            onOpenDetail: _openDetail,
            onOpenInBrowser: _openInBrowser,
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: tokens.surfaceCanvas,
          border: Border(
            top: BorderSide(color: tokens.border, width: tokens.borderWidth),
          ),
        ),
        child: NavigationBar(
          height: 58,
          backgroundColor: tokens.surfaceCanvas,
          indicatorColor: tokens.primary.withValues(alpha: 0.18),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: _navIndex,
          onDestinationSelected: (idx) => setState(() => _navIndex = idx),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Feed',
            ),
            NavigationDestination(
              icon: Icon(Icons.tag_rounded),
              selectedIcon: Icon(Icons.tag_rounded),
              label: 'Tags',
            ),
            NavigationDestination(
              icon: Icon(Icons.search_rounded),
              selectedIcon: Icon(Icons.search_rounded),
              label: 'Suche',
            ),
            NavigationDestination(
              icon: Icon(Icons.library_music_outlined),
              selectedIcon: Icon(Icons.library_music_rounded),
              label: 'Bibliothek',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune_rounded),
              selectedIcon: Icon(Icons.tune_rounded),
              label: 'System',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedTab(AudiochanThemeTokens tokens) {
    return RefreshIndicator(
      color: tokens.primary,
      onRefresh: () => _loadFeed(forceRefresh: true),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // 1. Hero Search Bar with iridescent Audiochan glow backdrop
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  colors: tokens.isDark
                      ? [
                          const Color(0xFF1D1030),
                          const Color(0xFF140B24),
                          const Color(0xFF1E0D28),
                        ]
                      : [
                          const Color(0xFFF3E8FF),
                          const Color(0xFFFAF5FF),
                          const Color(0xFFFDF2F8),
                        ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border.all(
                  color: tokens.primary.withValues(alpha: 0.28),
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _heroSearchController,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _submitSearch,
                      decoration: InputDecoration(
                        hintText: 'Audios, Scripts, u/creator, #tag…',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          size: 19,
                          color: tokens.contentTertiary,
                        ),
                        suffixIcon: _heroSearchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.close_rounded, size: 17),
                                onPressed: () {
                                  _heroSearchController.clear();
                                  _submitSearch('');
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 18+ Toggle Pill matching audiochan.com
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => _updateFilter(
                      _filter.copyWith(allowNsfw: !_filter.allowNsfw),
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        color: _filter.allowNsfw
                            ? const Color(0xFFEC4899).withValues(alpha: 0.22)
                            : tokens.surfaceRaised,
                        border: Border.all(
                          color: _filter.allowNsfw
                              ? const Color(0xFFEC4899)
                              : tokens.borderStrong,
                        ),
                      ),
                      child: Text(
                        _filter.allowNsfw ? '18+' : 'SFW',
                        style: TextStyle(
                          color: _filter.allowNsfw
                              ? const Color(0xFFF472B6)
                              : tokens.contentSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 2. Content-Type Tabs (`Audios` | `Scripts` | `Tags`)
          SliverToBoxAdapter(
            child: Container(
              height: 44,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: tokens.border)),
              ),
              child: Row(
                children: [
                  _UnderlineTab(
                    label: 'Audios',
                    active: _filter.kind == ContentKind.audio,
                    onTap: () => _updateFilter(
                      _filter.copyWith(kind: ContentKind.audio),
                    ),
                  ),
                  _UnderlineTab(
                    label: 'Scripts',
                    active: _filter.kind == ContentKind.script,
                    onTap: () => _updateFilter(
                      _filter.copyWith(kind: ContentKind.script),
                    ),
                  ),
                  _UnderlineTab(
                    label: 'Tags',
                    active: false,
                    onTap: () => setState(() => _navIndex = 1),
                  ),
                ],
              ),
            ),
          ),

          // 3. Feed Sort Tabs (`For You` | `Trending` | `New`) + Filter Toggle
          SliverToBoxAdapter(
            child: Container(
              height: 44,
              padding: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: tokens.border)),
              ),
              child: Row(
                children: [
                  _UnderlineTab(
                    label: 'For You',
                    active: _filter.sort == FeedSort.forYou,
                    onTap: () => _updateFilter(
                      _filter.copyWith(sort: FeedSort.forYou),
                    ),
                  ),
                  _UnderlineTab(
                    label: 'Trending',
                    active: _filter.sort == FeedSort.trending,
                    onTap: () => _updateFilter(
                      _filter.copyWith(sort: FeedSort.trending),
                    ),
                  ),
                  _UnderlineTab(
                    label: 'New',
                    active: _filter.sort == FeedSort.newest,
                    onTap: () => _updateFilter(
                      _filter.copyWith(sort: FeedSort.newest),
                    ),
                  ),
                  IconButton(
                    tooltip: _showFilterRow ? 'Filter ausblenden' : 'Filter',
                    onPressed: () =>
                        setState(() => _showFilterRow = !_showFilterRow),
                    icon: Icon(
                      Icons.filter_list_rounded,
                      size: 20,
                      color: _filter.hasActiveFilters
                          ? tokens.primaryLight
                          : tokens.contentTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 4. Expandable Filter Chips Row (Audience, Length, Active Tags)
          if (_showFilterRow)
            SliverToBoxAdapter(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: Row(
                  children: [
                    _FilterDropdownPill(
                      label: _filter.audience ?? 'Audience',
                      active: _filter.audience != null,
                      onTap: () => _showAudiencePicker(context),
                    ),
                    if (_filter.kind == ContentKind.audio) ...[
                      const SizedBox(width: 8),
                      _FilterDropdownPill(
                        label: _durationLabel(_filter.duration),
                        active: _filter.duration != DurationBucket.all,
                        onTap: () => _showDurationPicker(context),
                      ),
                    ],
                    for (final tag in _filter.selectedTags) ...[
                      const SizedBox(width: 8),
                      InputChip(
                        label: Text('#$tag'),
                        selected: true,
                        selectedColor: tokens.primary.withValues(alpha: 0.22),
                        onDeleted: () {
                          final next = List<String>.from(_filter.selectedTags)
                            ..remove(tag);
                          _updateFilter(_filter.copyWith(selectedTags: next));
                        },
                      ),
                    ],
                    if (_filter.hasActiveFilters) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () {
                          _heroSearchController.clear();
                          _searchTabController.clear();
                          _updateFilter(
                            FeedFilter(
                              kind: _filter.kind,
                              sort: _filter.sort,
                              allowNsfw: _filter.allowNsfw,
                            ),
                          );
                        },
                        child: const Text('Zurücksetzen'),
                      ),
                    ],
                  ],
                ),
              ),
            ),

          // 5. Status / Cache / Warning Banner
          if (_feedWarning != null || _feedOrigin != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                child: _OriginStatusStrip(
                  origin: _feedOrigin,
                  warning: _feedWarning,
                ),
              ),
            ),

          // 6. Main Feed Content / Loading / Error State
          if (_loadingFeed && _feedItems.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 14),
                      Text('Lade öffentliche Inhalte von audiochan.com…'),
                    ],
                  ),
                ),
              ),
            )
          else if (_feedError != null && _feedItems.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _ErrorStateView(
                error: _feedError!,
                onRetry: () => _loadFeed(forceRefresh: true),
              ),
            )
          else if (_feedItems.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.headphones_outlined,
                        size: 46,
                        color: tokens.contentTertiary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Keine passenden Einträge gefunden',
                        style: TextStyle(
                          color: tokens.contentPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Passe deine Filter an oder ziehe zum Aktualisieren nach unten.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: tokens.contentTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 24),
              sliver: SliverList.builder(
                itemCount: _feedItems.length,
                itemBuilder: (context, idx) {
                  final item = _feedItems[idx];
                  return ListenableBuilder(
                    listenable: widget.library,
                    builder: (_, _) => AudioFeedCard(
                      item: item,
                      player: widget.player,
                      isFavorite: _favoriteIds.contains(item.id),
                      isDownloaded: widget.library.isDownloaded(item.id),
                      downloadProgress:
                          widget.library.downloadProgress(item.id),
                      onTapCard: () => _openDetail(item),
                      onToggleFavorite: () => _toggleFavorite(item.id),
                      onTapTag: _applyTagFilter,
                      onAddToPlaylist: () => _openAddToPlaylist(item),
                      onDownloadOffline: () => _downloadItem(item),
                      onAddToQueue: () {
                        widget.player.addToQueue(item);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '"${item.title}" zur Warteschlange hinzugefügt',
                            ),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchTab(AudiochanThemeTokens tokens) {
    const shortcuts = [
      ('u/', 'Nach Creator suchen'),
      ('#', 'Nach Tag filtern'),
      ('!', 'Tag ausblenden'),
      ('a/', 'Nur Audios durchsuchen'),
      ('s/', 'Nur Scripts durchsuchen'),
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: TextField(
            controller: _searchTabController,
            textInputAction: TextInputAction.search,
            onSubmitted: _submitSearch,
            decoration: InputDecoration(
              hintText: 'Suche Audios, Scripts, u/creator, #tag…',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(
                tooltip: 'Suchen',
                icon: Icon(Icons.arrow_forward_rounded, color: tokens.primary),
                onPressed: () => _submitSearch(_searchTabController.text),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: shortcuts.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final (prefix, desc) = shortcuts[idx];
              return ActionChip(
                label: Text('$prefix  $desc'),
                onPressed: () {
                  final existing = _searchTabController.text.trim();
                  final next = existing.isEmpty ? prefix : '$existing $prefix';
                  _searchTabController.text = next;
                  _searchTabController.selection = TextSelection.fromPosition(
                    TextPosition(offset: next.length),
                  );
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loadingFeed
              ? const Center(child: CircularProgressIndicator())
              : _feedItems.isEmpty
                  ? Center(
                      child: Text(
                        'Keine Suchergebnisse für "${_filter.query}"',
                        style: TextStyle(color: tokens.contentTertiary),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: _feedItems.length,
                      itemBuilder: (_, idx) {
                        final item = _feedItems[idx];
                        return ListenableBuilder(
                          listenable: widget.library,
                          builder: (_, _) => AudioFeedCard(
                            item: item,
                            player: widget.player,
                            isFavorite: _favoriteIds.contains(item.id),
                            isDownloaded: widget.library.isDownloaded(item.id),
                            downloadProgress:
                                widget.library.downloadProgress(item.id),
                            onTapCard: () => _openDetail(item),
                            onToggleFavorite: () => _toggleFavorite(item.id),
                            onTapTag: _applyTagFilter,
                            onAddToQueue: () => widget.player.addToQueue(item),
                            onAddToPlaylist: () => _openAddToPlaylist(item),
                            onDownloadOffline: () => _downloadItem(item),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  void _showAudiencePicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.acTokens.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Audience wählen',
                  style: TextStyle(
                    color: ctx.acTokens.contentPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Alle'),
                      selected: _filter.audience == null,
                      onSelected: (_) {
                        Navigator.of(ctx).pop();
                        _updateFilter(_filter.copyWith(clearAudience: true));
                      },
                    ),
                    for (final opt in _audienceOptions)
                      ChoiceChip(
                        label: Text(opt),
                        selected: _filter.audience == opt,
                        onSelected: (_) {
                          Navigator.of(ctx).pop();
                          _updateFilter(_filter.copyWith(audience: opt));
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showDurationPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.acTokens.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final bucket in DurationBucket.values)
                ListTile(
                  title: Text(_durationLabel(bucket)),
                  trailing: _filter.duration == bucket
                      ? Icon(Icons.check_rounded, color: ctx.acTokens.primary)
                      : null,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _updateFilter(_filter.copyWith(duration: bucket));
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  static String _durationLabel(DurationBucket bucket) {
    switch (bucket) {
      case DurationBucket.all:
        return 'Länge';
      case DurationBucket.under10:
        return 'Unter 10 Min';
      case DurationBucket.from10To30:
        return '10–30 Min';
      case DurationBucket.from30To60:
        return '30–60 Min';
      case DurationBucket.over60:
        return '60+ Min';
    }
  }
}

class _UnderlineTab extends StatelessWidget {
  const _UnderlineTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? tokens.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? tokens.contentPrimary : tokens.contentTertiary,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              fontSize: 13.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterDropdownPill extends StatelessWidget {
  const _FilterDropdownPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return Material(
      color: active
          ? tokens.primary.withValues(alpha: 0.2)
          : tokens.surfaceRaised,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active ? tokens.primary : tokens.borderStrong,
              width: tokens.borderWidth,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: active ? tokens.primaryLight : tokens.contentSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: active ? tokens.primaryLight : tokens.contentTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OriginStatusStrip extends StatelessWidget {
  const _OriginStatusStrip({this.origin, this.warning});

  final DataOrigin? origin;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final String label;
    final IconData icon;

    switch (origin) {
      case DataOrigin.liveHtml:
        label = warning ?? 'Live-HTML von audiochan.com geladen';
        icon = Icons.check_circle_outline_rounded;
        break;
      case DataOrigin.liveSitemap:
        label = warning ?? 'Live-Index über audiochan.com/sitemap.xml';
        icon = Icons.rss_feed_rounded;
        break;
      case DataOrigin.cachedFresh:
        label = warning ?? 'Aus lokalem Cache geladen (Pull-to-Refresh für Live-Update)';
        icon = Icons.bolt_rounded;
        break;
      case DataOrigin.cachedStaleOffline:
        label = warning ?? 'Offline-Modus: Zwischengespeicherte Daten';
        icon = Icons.cloud_off_rounded;
        break;
      case null:
        if (warning == null) return const SizedBox.shrink();
        label = warning!;
        icon = Icons.info_outline_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tokens.surfaceOverlay,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: tokens.primaryLight),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: tokens.contentTertiary, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorStateView extends StatelessWidget {
  const _ErrorStateView({
    required this.error,
    required this.onRetry,
  });

  final ScraperException error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              error is NetworkUnavailableException
                  ? Icons.wifi_off_rounded
                  : Icons.error_outline_rounded,
              size: 48,
              color: tokens.dangerLight,
            ),
            const SizedBox(height: 12),
            Text(
              'Laden fehlgeschlagen',
              style: TextStyle(
                color: tokens.contentPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error.userMessage,
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.contentSecondary, fontSize: 13.5),
            ),
            if (error.technicalDetails != null) ...[
              const SizedBox(height: 6),
              Text(
                error.technicalDetails!,
                textAlign: TextAlign.center,
                style: TextStyle(color: tokens.contentTertiary, fontSize: 11.5),
              ),
            ],
            if (error.isRetryable) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Erneut versuchen'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.primaryButton,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

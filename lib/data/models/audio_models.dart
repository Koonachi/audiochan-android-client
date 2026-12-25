import 'dart:math';

enum ContentKind { audio, script }

enum FeedSort { forYou, trending, newest }

enum DurationBucket {
  all,
  under10,
  from10To30,
  from30To60,
  over60,
}

enum DataOrigin {
  liveHtml,
  liveSitemap,
  cachedFresh,
  cachedStaleOffline,
}

class CreatorInfo {
  const CreatorInfo({
    required this.username,
    this.displayName,
    this.avatarUrl,
    this.profileUrl,
    this.externalLinks = const {},
  });

  final String username;
  final String? displayName;
  final String? avatarUrl;
  final String? profileUrl;
  final Map<String, String> externalLinks;

  String get label =>
      (displayName != null && displayName!.trim().isNotEmpty)
          ? displayName!.trim()
          : username;

  String get handle => username.startsWith('u/') ? username : 'u/$username';

  Map<String, dynamic> toJson() => {
        'username': username,
        'displayName': displayName,
        'avatarUrl': avatarUrl,
        'profileUrl': profileUrl,
        'externalLinks': externalLinks,
      };

  factory CreatorInfo.fromJson(Map<String, dynamic> json) {
    final rawLinks = json['externalLinks'];
    return CreatorInfo(
      username: (json['username'] as String?) ?? 'unknown',
      displayName: json['displayName'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      profileUrl: json['profileUrl'] as String?,
      externalLinks: rawLinks is Map
          ? rawLinks.map((k, v) => MapEntry(k.toString(), v.toString()))
          : const {},
    );
  }
}

class AudioItem {
  const AudioItem({
    required this.id,
    required this.title,
    required this.pageUrl,
    required this.creator,
    this.kind = ContentKind.audio,
    this.audienceBadges = const [],
    this.isSfw = true,
    this.tags = const [],
    this.durationSeconds,
    this.durationLabel,
    this.excerpt,
    this.directAudioUrl,
    this.publishedDate,
    this.waveform = const [],
    this.isSitemapStub = false,
  });

  final String id;
  final String title;
  final String pageUrl;
  final CreatorInfo creator;
  final ContentKind kind;
  final List<String> audienceBadges;
  final bool isSfw;
  final List<String> tags;
  final int? durationSeconds;
  final String? durationLabel;
  final String? excerpt;
  final String? directAudioUrl;
  final String? publishedDate;
  final List<double> waveform;
  final bool isSitemapStub;

  String get formattedDuration {
    if (durationLabel != null && durationLabel!.isNotEmpty) {
      return durationLabel!;
    }
    final secs = durationSeconds;
    if (secs == null || secs <= 0) return '--:--';
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  /// Generates deterministic mirrored waveform bar heights when the HTML does
  /// not expose raw amplitude data.
  List<double> get resolvedWaveform {
    if (waveform.length >= 16) return waveform;
    final rng = Random(id.hashCode);
    return List<double>.generate(44, (i) {
      final envelope = sin((i / 43.0) * pi).clamp(0.18, 1.0);
      final variation = 0.25 + rng.nextDouble() * 0.75;
      return (envelope * variation).clamp(0.12, 1.0);
    });
  }

  AudioItem copyWith({
    String? title,
    CreatorInfo? creator,
    List<String>? audienceBadges,
    bool? isSfw,
    List<String>? tags,
    int? durationSeconds,
    String? durationLabel,
    String? excerpt,
    String? directAudioUrl,
    String? publishedDate,
    List<double>? waveform,
    bool? isSitemapStub,
  }) {
    return AudioItem(
      id: id,
      title: title ?? this.title,
      pageUrl: pageUrl,
      creator: creator ?? this.creator,
      kind: kind,
      audienceBadges: audienceBadges ?? this.audienceBadges,
      isSfw: isSfw ?? this.isSfw,
      tags: tags ?? this.tags,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      durationLabel: durationLabel ?? this.durationLabel,
      excerpt: excerpt ?? this.excerpt,
      directAudioUrl: directAudioUrl ?? this.directAudioUrl,
      publishedDate: publishedDate ?? this.publishedDate,
      waveform: waveform ?? this.waveform,
      isSitemapStub: isSitemapStub ?? this.isSitemapStub,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'pageUrl': pageUrl,
        'creator': creator.toJson(),
        'kind': kind.name,
        'audienceBadges': audienceBadges,
        'isSfw': isSfw,
        'tags': tags,
        'durationSeconds': durationSeconds,
        'durationLabel': durationLabel,
        'excerpt': excerpt,
        'directAudioUrl': directAudioUrl,
        'publishedDate': publishedDate,
        'waveform': waveform,
        'isSitemapStub': isSitemapStub,
      };

  factory AudioItem.fromJson(Map<String, dynamic> json) {
    return AudioItem(
      id: json['id'] as String,
      title: json['title'] as String,
      pageUrl: json['pageUrl'] as String,
      creator: CreatorInfo.fromJson(json['creator'] as Map<String, dynamic>),
      kind: (json['kind'] as String?) == 'script'
          ? ContentKind.script
          : ContentKind.audio,
      audienceBadges: ((json['audienceBadges'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      isSfw: (json['isSfw'] as bool?) ?? true,
      tags: ((json['tags'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      durationSeconds: json['durationSeconds'] as int?,
      durationLabel: json['durationLabel'] as String?,
      excerpt: json['excerpt'] as String?,
      directAudioUrl: json['directAudioUrl'] as String?,
      publishedDate: json['publishedDate'] as String?,
      waveform: ((json['waveform'] as List?) ?? const [])
          .map((e) => (e as num).toDouble())
          .toList(),
      isSitemapStub: (json['isSitemapStub'] as bool?) ?? false,
    );
  }
}

class CommentItem {
  const CommentItem({
    required this.author,
    required this.body,
    this.timestamp,
  });

  final String author;
  final String body;
  final String? timestamp;

  Map<String, dynamic> toJson() => {
        'author': author,
        'body': body,
        'timestamp': timestamp,
      };

  factory CommentItem.fromJson(Map<String, dynamic> json) => CommentItem(
        author: (json['author'] as String?) ?? 'Listener',
        body: (json['body'] as String?) ?? '',
        timestamp: json['timestamp'] as String?,
      );
}

class AudioDetail {
  const AudioDetail({
    required this.item,
    this.description = '',
    this.credits = const {},
    this.comments = const [],
    this.relatedItems = const [],
    this.requiresWebVerification = false,
  });

  final AudioItem item;
  final String description;
  final Map<String, String> credits;
  final List<CommentItem> comments;
  final List<AudioItem> relatedItems;
  final bool requiresWebVerification;

  Map<String, dynamic> toJson() => {
        'item': item.toJson(),
        'description': description,
        'credits': credits,
        'comments': comments.map((e) => e.toJson()).toList(),
        'relatedItems': relatedItems.map((e) => e.toJson()).toList(),
        'requiresWebVerification': requiresWebVerification,
      };

  factory AudioDetail.fromJson(Map<String, dynamic> json) {
    return AudioDetail(
      item: AudioItem.fromJson(json['item'] as Map<String, dynamic>),
      description: (json['description'] as String?) ?? '',
      credits: ((json['credits'] as Map?) ?? const {})
          .map((k, v) => MapEntry(k.toString(), v.toString())),
      comments: ((json['comments'] as List?) ?? const [])
          .map((e) => CommentItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      relatedItems: ((json['relatedItems'] as List?) ?? const [])
          .map((e) => AudioItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      requiresWebVerification:
          (json['requiresWebVerification'] as bool?) ?? false,
    );
  }
}

class TagCategory {
  const TagCategory({
    required this.name,
    required this.group,
    this.isFormat = false,
    this.itemCount,
  });

  final String name;
  final String group;
  final bool isFormat;
  final int? itemCount;

  Map<String, dynamic> toJson() => {
        'name': name,
        'group': group,
        'isFormat': isFormat,
        'itemCount': itemCount,
      };

  factory TagCategory.fromJson(Map<String, dynamic> json) => TagCategory(
        name: json['name'] as String,
        group: (json['group'] as String?) ?? 'Tags',
        isFormat: (json['isFormat'] as bool?) ?? false,
        itemCount: json['itemCount'] as int?,
      );
}

class FeedFilter {
  const FeedFilter({
    this.kind = ContentKind.audio,
    this.sort = FeedSort.forYou,
    this.audience,
    this.duration = DurationBucket.all,
    this.selectedTags = const [],
    this.blockedTags = const [],
    this.allowNsfw = false,
    this.query = '',
  });

  final ContentKind kind;
  final FeedSort sort;
  final String? audience;
  final DurationBucket duration;
  final List<String> selectedTags;
  final List<String> blockedTags;
  final bool allowNsfw;
  final String query;

  bool get hasActiveFilters =>
      audience != null ||
      duration != DurationBucket.all ||
      selectedTags.isNotEmpty ||
      blockedTags.isNotEmpty ||
      query.trim().isNotEmpty;

  FeedFilter copyWith({
    ContentKind? kind,
    FeedSort? sort,
    String? audience,
    bool clearAudience = false,
    DurationBucket? duration,
    List<String>? selectedTags,
    List<String>? blockedTags,
    bool? allowNsfw,
    String? query,
  }) {
    return FeedFilter(
      kind: kind ?? this.kind,
      sort: sort ?? this.sort,
      audience: clearAudience ? null : (audience ?? this.audience),
      duration: duration ?? this.duration,
      selectedTags: selectedTags ?? this.selectedTags,
      blockedTags: blockedTags ?? this.blockedTags,
      allowNsfw: allowNsfw ?? this.allowNsfw,
      query: query ?? this.query,
    );
  }
}

class ScrapeResult<T> {
  const ScrapeResult({
    required this.data,
    required this.origin,
    required this.fetchedAt,
    this.warningMessage,
  });

  final T data;
  final DataOrigin origin;
  final DateTime fetchedAt;
  final String? warningMessage;

  bool get isFromCache =>
      origin == DataOrigin.cachedFresh ||
      origin == DataOrigin.cachedStaleOffline;
}

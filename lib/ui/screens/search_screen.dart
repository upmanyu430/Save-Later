import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_haptics.dart';
import '../widgets/neo_box.dart';
import '../widgets/neo_button.dart';
import '../widgets/neo_tag_badge.dart';
import '../widgets/bookmark_grid_item.dart';
import '../widgets/neo_pressable.dart';
import '../widgets/pin_icon.dart';
import '../widgets/stored_icon.dart';
import '../../providers/providers.dart';
import '../../models/bookmark.dart';
import '../../models/collection.dart';
import 'package:save_later/config/app_constants.dart';

enum LibraryTab {
  overview,
  collections,
  saves,
  pinned,
  tags,
}

class SearchScreen extends ConsumerStatefulWidget {
  final LibraryTab initialTab;

  const SearchScreen({
    super.key,
    this.initialTab = LibraryTab.overview,
  });

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ValueNotifier<String> _searchQueryNotifier = ValueNotifier<String>('');
  late LibraryTab _selectedTab;
  String? _selectedTagFilter;

  List<Bookmark>? _cachedBookmarksRef;
  List<Bookmark>? _lastPrioritizedBookmarks;
  int _pinnedCount = 0;

  void _prioritizeSearchBookmarks(List<Bookmark> bookmarks) {
    if (bookmarks.isEmpty || identical(bookmarks, _lastPrioritizedBookmarks)) {
      return;
    }
    _lastPrioritizedBookmarks = bookmarks;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(thumbnailPreloaderProvider).prioritizeBookmarks(
            bookmarks,
            context: context,
          );
    });
  }
  List<Bookmark> _pinnedBookmarks = const [];
  Map<int, ({int total, int unread})> _collectionStats = const {};
  List<MapEntry<String, int>> _sortedTagEntries = const [];

  void _ensureStats(List<Bookmark> allBookmarks) {
    if (identical(_cachedBookmarksRef, allBookmarks)) return;
    _cachedBookmarksRef = allBookmarks;

    var pinnedCount = 0;
    final pinned = <Bookmark>[];
    final colStats = <int, ({int total, int unread})>{};
    final tagCounts = <String, int>{};

    for (final b in allBookmarks) {
      if (b.isPinned) {
        pinnedCount++;
        pinned.add(b);
      }
      final colId = b.collection.value?.id;
      if (colId != null) {
        final prev = colStats[colId];
        colStats[colId] = (
          total: (prev?.total ?? 0) + 1,
          unread: (prev?.unread ?? 0) + (b.isRead ? 0 : 1),
        );
      }
      for (final t in b.tags) {
        final clean = t.trim();
        if (clean.isNotEmpty) {
          tagCounts[clean] = (tagCounts[clean] ?? 0) + 1;
        }
      }
    }

    final sortedTags = tagCounts.entries.toList()
      ..sort((a, b) {
        final cmp = b.value.compareTo(a.value);
        if (cmp != 0) return cmp;
        return a.key.toLowerCase().compareTo(b.key.toLowerCase());
      });

    _pinnedCount = pinnedCount;
    _pinnedBookmarks = pinned;
    _collectionStats = colStats;
    _sortedTagEntries = sortedTags;
  }

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab;
    _searchController.addListener(_onSearchChanged);
  }

  void _onSearchChanged() {
    final next = _searchController.text.toLowerCase();
    if (_searchQueryNotifier.value != next) {
      _searchQueryNotifier.value = next;
    }
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    _searchQueryNotifier.dispose();
    super.dispose();
  }

  Widget _buildStatTab({
    IconData? icon,
    Widget Function(Color color)? iconBuilder,
    required String count,
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final colors = context.appColors;
    final fgColor = isSelected ? colors.textPrimary : colors.onAccent;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (iconBuilder != null)
          iconBuilder(fgColor)
        else
          Icon(icon!, size: 20, color: fgColor),
        const SizedBox(height: 2),
        Text(
          count,
          style: TextStyle(
            fontFamily: 'Gabarito',
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: fgColor,
            height: 1.0,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Gabarito',
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: fgColor,
          ),
        ),
      ],
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        AppHaptics.lightImpact();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? colors.card : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? colors.border : Colors.transparent,
            width: 2.0,
          ),
        ),
        child: content,
      ),
    );
  }

  Widget _buildLibraryStats(
    int collectionsCount,
    int bookmarksCount,
    int pinnedCount,
    int tagsCount,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final colors = context.appColors;
    return NeoBox(
      color: const Color(0xFFFFD166), // Yellow
      borderColor: colors.onAccent,
      shadowColor: colors.shadow,
      borderRadius: 16.0,
      borderWidth: 2.5,
      shadowOffset: 3.0,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 27),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  l10n.yourLibrary,
                  style: TextStyle(
                    fontFamily: 'Gabarito',
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: colors.onAccent,
                    letterSpacing: 0.5,
                  ),
                ),
                if (_selectedTab != LibraryTab.overview)
                  GestureDetector(
                    onTap: () {
                      AppHaptics.lightImpact();
                      setState(() {
                        _selectedTab = LibraryTab.overview;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.card,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: colors.border,
                          width: 2.0,
                        ),
                      ),
                      child: Text(
                        l10n.overview,
                        style: TextStyle(
                          fontFamily: 'Gabarito',
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _buildStatTab(
                  icon: Icons.folder_outlined,
                  count: '$collectionsCount',
                  label: l10n.collections,
                  isSelected: _selectedTab == LibraryTab.collections,
                  onTap: () => setState(() => _selectedTab =
                      _selectedTab == LibraryTab.collections
                          ? LibraryTab.overview
                          : LibraryTab.collections),
                ),
              ),
              Expanded(
                child: _buildStatTab(
                  icon: Icons.link,
                  count: '$bookmarksCount',
                  label: l10n.saves,
                  isSelected: _selectedTab == LibraryTab.saves,
                  onTap: () => setState(() => _selectedTab =
                      _selectedTab == LibraryTab.saves
                          ? LibraryTab.overview
                          : LibraryTab.saves),
                ),
              ),
              Expanded(
                child: _buildStatTab(
                  iconBuilder: (fg) => PinIcon(
                    size: 20,
                    isPinned: true,
                    color: fg,
                  ),
                  count: '$pinnedCount',
                  label: l10n.pinned,
                  isSelected: _selectedTab == LibraryTab.pinned,
                  onTap: () => setState(() => _selectedTab =
                      _selectedTab == LibraryTab.pinned
                          ? LibraryTab.overview
                          : LibraryTab.pinned),
                ),
              ),
              Expanded(
                child: _buildStatTab(
                  icon: Icons.local_offer_outlined,
                  count: '$tagsCount',
                  label: l10n.tags,
                  isSelected: _selectedTab == LibraryTab.tags,
                  onTap: () => setState(() => _selectedTab =
                      _selectedTab == LibraryTab.tags
                          ? LibraryTab.overview
                          : LibraryTab.tags),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecentCard(Bookmark bookmark) {
    return Container(
      width: _recentCardWidth(context),
      height: AppDimensions.gridBookmarkCardHeight,
      margin: const EdgeInsets.only(right: AppDimensions.gridSpacingMd),
      child: BookmarkGridItem(
        key: ValueKey('recent_bookmark_${bookmark.id}'),
        bookmark: bookmark,
        showCollectionPill: true,
      ),
    );
  }

  double _recentCardWidth(BuildContext context) {
    final availableWidth = MediaQuery.sizeOf(context).width -
        (AppDimensions.paddingLg * 2);
    final columnCount = (availableWidth /
            (AppDimensions.gridMaxCrossAxisExtent + AppDimensions.gridSpacingMd))
        .ceil()
        .clamp(1, 10)
        .toInt();
    return (availableWidth -
            (columnCount - 1) * AppDimensions.gridSpacingMd) /
        columnCount;
  }

  Widget _buildActiveSectionHeader(
    AppLocalizations l10n,
    List<Bookmark> allBookmarks,
  ) {
    final colors = context.appColors;
    switch (_selectedTab) {
      case LibraryTab.collections:
        return Row(
          children: [
            Icon(Icons.folder_outlined, size: 18, color: colors.textPrimary),
            const SizedBox(width: 8),
            Text(
              l10n.collections.toUpperCase(),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: colors.textPrimary,
                letterSpacing: 0.5,
              ),
            ),
          ],
        );
      case LibraryTab.saves:
        return Row(
          children: [
            Icon(Icons.link, size: 18, color: colors.textPrimary),
            const SizedBox(width: 8),
            Text(
              l10n.saves.toUpperCase(),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: colors.textPrimary,
                letterSpacing: 0.5,
              ),
            ),
          ],
        );
      case LibraryTab.pinned:
        return Row(
          children: [
            PinIcon(size: 18, isPinned: true, color: colors.textPrimary),
            const SizedBox(width: 8),
            Text(
              l10n.pinned.toUpperCase(),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: colors.textPrimary,
                letterSpacing: 0.5,
              ),
            ),
          ],
        );
      case LibraryTab.tags:
        final displayedCount = _sortedTagEntries.length;
        return Row(
          children: [
            Icon(
              Icons.local_offer_outlined,
              size: 18,
              color: colors.textPrimary,
            ),
            const SizedBox(width: 8),
            Text(
              l10n.tagsLabel,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: colors.textPrimary,
                letterSpacing: 0.5,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.card,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.border, width: 1.5),
              ),
              child: Text(
                '$displayedCount',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        );
      case LibraryTab.overview:
        return Row(
          children: [
            Icon(Icons.schedule, color: colors.textPrimary, size: 20),
            const SizedBox(width: AppDimensions.paddingSm),
            Text(
              l10n.recentlySaved,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: colors.textPrimary,
                letterSpacing: 0.5,
              ),
            ),
          ],
        );
    }
  }

  List<Widget> _buildCollectionsSlivers(
    List<BookmarkCollection> collections,
    AppLocalizations l10n,
  ) {
    final colors = context.appColors;
    if (collections.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(Icons.folder_open_outlined,
                      size: 48, color: colors.textMuted),
                  const SizedBox(height: 12),
                  Text(
                    l10n.myCollections,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return [
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final col = collections[index];
            final stats = _collectionStats[col.id];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _buildCollectionListRow(
                col: col,
                itemCount: stats?.total ?? 0,
                newCount: stats?.unread ?? 0,
                l10n: l10n,
              ),
            );
          },
          childCount: collections.length,
        ),
      ),
    ];
  }

  Widget _buildCollectionListRow({
    required BookmarkCollection col,
    required int itemCount,
    required int newCount,
    required AppLocalizations l10n,
  }) {
    final colors = context.appColors;
    final iconFg =
        col.color.computeLuminance() > 0.5 ? Colors.black : Colors.white;

    return NeoPressable(
      key: ValueKey('search_col_${col.id}'),
      onTap: () => context.push('/collection/${col.id}', extra: col),
      shadowOffset: 2.0,
      scaleSquash: 0.015,
      child: const SizedBox.shrink(),
      childBuilder: (context, t, shadowOffset, _) {
        return NeoBox(
          borderRadius: AppDimensions.radiusLg,
          borderWidth: AppDimensions.borderWidthMd,
          shadowOffset: shadowOffset,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: col.color,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.border,
                    width: 2,
                  ),
                ),
                child: Icon(
                  storedIcon(col.iconCodePoint, col.iconFontFamily),
                  color: iconFg,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      col.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      l10n.itemsCount(itemCount),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (newCount > 0) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFD166),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colors.onAccent,
                      width: 1.5,
                    ),
                  ),
                  child: Text(
                    '$newCount ${l10n.newBadge}',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: colors.onAccent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Icon(
                Icons.chevron_right,
                color: colors.textSecondary,
                size: 22,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBookmarkSliverGrid(
    List<Bookmark> bookmarks, {
    required String keyPrefix,
  }) {
    _prioritizeSearchBookmarks(bookmarks);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        const maxCrossAxisExtent = AppDimensions.gridMaxCrossAxisExtent;
        const crossAxisSpacing = AppDimensions.gridSpacingMd;
        const desiredCardHeight = AppDimensions.gridBookmarkCardHeight;
        final gridWidth = constraints.crossAxisExtent;
        final columnCount =
            (gridWidth / (maxCrossAxisExtent + crossAxisSpacing))
                .ceil()
                .clamp(1, 10)
                .toInt();

        return SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columnCount,
            crossAxisSpacing: crossAxisSpacing,
            mainAxisSpacing: AppDimensions.gridSpacingMd,
            mainAxisExtent: desiredCardHeight,
          ),
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final b = bookmarks[index];
              return BookmarkGridItem(
                key: ValueKey('${keyPrefix}_${b.id}'),
                bookmark: b,
                showCollectionPill: true,
              );
            },
            childCount: bookmarks.length,
            addAutomaticKeepAlives: false,
          ),
        );
      },
    );
  }

  List<Widget> _buildSavesSlivers(
    List<Bookmark> allBookmarks,
  ) {
    final colors = context.appColors;
    if (allBookmarks.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(
                children: [
                  Icon(Icons.bookmark_border,
                      size: 48, color: colors.textMuted),
                  const SizedBox(height: 12),
                  Text(
                    'No saves yet',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return [
      _buildBookmarkSliverGrid(allBookmarks, keyPrefix: 'all_bookmark'),
    ];
  }

  List<Widget> _buildPinnedSlivers() {
    final colors = context.appColors;
    final pinned = _pinnedBookmarks;

    if (pinned.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Center(
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
              child: Column(
                children: [
                  PinIcon(
                    size: 48,
                    isPinned: true,
                    color: colors.textMuted,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No pinned saves',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Pin your favorite saves to quickly find them here',
                    style: TextStyle(fontSize: 13, color: colors.textMuted),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return [
      _buildBookmarkSliverGrid(pinned, keyPrefix: 'pinned_bookmark'),
    ];
  }

  List<Widget> _buildTagsSlivers(List<Bookmark> allBookmarks) {
    final colors = context.appColors;

    if (_sortedTagEntries.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.local_offer_outlined,
                      size: 48, color: colors.textMuted),
                  const SizedBox(height: 12),
                  Text(
                    'No tags yet',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Add tags to your bookmarks to browse them here',
                    style: TextStyle(fontSize: 13, color: colors.textMuted),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    final displayedTags = _sortedTagEntries;

    // Filter bookmarks for currently selected tag
    final matchingBookmarks = _selectedTagFilter == null
        ? const <Bookmark>[]
        : allBookmarks.where((b) {
            final target = _selectedTagFilter!.startsWith('#')
                ? _selectedTagFilter!.substring(1).trim().toLowerCase()
                : _selectedTagFilter!.trim().toLowerCase();
            return b.tags.any((t) {
              final clean = t.startsWith('#')
                  ? t.substring(1).trim().toLowerCase()
                  : t.trim().toLowerCase();
              return clean == target;
            });
          }).toList();

    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.center,
                runAlignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12.0,
                runSpacing: 16.0,
                children: List.generate(displayedTags.length, (index) {
                  final entry = displayedTags[index];
                  final tilt = NeoTagBadge.getTilt(index);
                  final isTagSelected = _selectedTagFilter != null &&
                      (_selectedTagFilter!.toLowerCase().trim() ==
                          entry.key.toLowerCase().trim());

                  return NeoTagBadge(
                    name: entry.key,
                    count: entry.value,
                    color: NeoTagBadge.getColor(entry.key, index),
                    tilt: tilt,
                    isSelected: isTagSelected,
                    onTap: () {
                      setState(() {
                        if (isTagSelected) {
                          _selectedTagFilter = null;
                        } else {
                          _selectedTagFilter = entry.key;
                        }
                      });
                    },
                  );
                }),
              ),
            ),
            if (_selectedTagFilter != null) ...[
              const SizedBox(height: 28),
              Row(
                children: [
                  Icon(
                    Icons.bookmark_outline,
                    size: 18,
                    color: colors.textPrimary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'TAGGED #${_selectedTagFilter!.toUpperCase()}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: colors.textPrimary,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: colors.card,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: colors.border, width: 1.5),
                    ),
                    child: Text(
                      '${matchingBookmarks.length}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (matchingBookmarks.isEmpty)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 32),
                    child: Column(
                      children: [
                        Icon(Icons.bookmark_border,
                            size: 40, color: colors.textMuted),
                        const SizedBox(height: 8),
                        Text(
                          'No bookmarks found with tag #$_selectedTagFilter',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ] else ...[
              const SizedBox(height: 24),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.touch_app_outlined,
                          size: 16, color: colors.textMuted),
                      const SizedBox(width: 6),
                      Text(
                        'Tap any tag above to view its bookmarks',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      if (_selectedTagFilter != null && matchingBookmarks.isNotEmpty)
        _buildBookmarkSliverGrid(
          matchingBookmarks,
          keyPrefix: 'tag_bookmark',
        ),
    ];
  }

  List<Widget> _buildOverviewSlivers(
    List<Bookmark> allBookmarks,
    AppLocalizations l10n,
  ) {
    final colors = context.appColors;
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Horizontal Cards
            if (allBookmarks.isNotEmpty)
              SizedBox(
                height: AppDimensions.gridBookmarkCardHeight,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  cacheExtent: 300.0,
                  itemCount: allBookmarks.length > 10 ? 10 : allBookmarks.length,
                  clipBehavior: Clip.none,
                  itemBuilder: (context, index) {
                    return _buildRecentCard(allBookmarks[index]);
                  },
                ),
              ),

            const SizedBox(height: 64),

            // Empty search state indicator
            Center(
              child: Icon(
                Icons.search,
                size: 64,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: AppDimensions.paddingLg),
            Center(
              child: Text(
                l10n.typeSomethingToSearch,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: AppDimensions.paddingXxl),
          ],
        ),
      ),
    ];
  }

  Widget _buildSearchResults(
    List<Bookmark> allBookmarks,
    String searchQuery,
    double bottomInset,
  ) {
    final colors = context.appColors;
    final isTagSearch = searchQuery.startsWith('#');
    final tagQuery = isTagSearch
        ? searchQuery.substring(1).trim().toLowerCase()
        : '';

    final results = allBookmarks.where((b) {
      if (isTagSearch) {
        if (tagQuery.isEmpty) return b.tags.isNotEmpty;
        return b.tags.any((t) {
          final clean = t.startsWith('#')
              ? t.substring(1).trim().toLowerCase()
              : t.trim().toLowerCase();
          return clean == tagQuery;
        });
      }

      final titleMatch = (b.title ?? '').toLowerCase().contains(searchQuery);
      final urlMatch = b.url.toLowerCase().contains(searchQuery);
      final tagMatch = b.tags.any((t) {
        final clean = t.startsWith('#')
            ? t.substring(1).trim().toLowerCase()
            : t.trim().toLowerCase();
        return clean.contains(searchQuery);
      });
      return titleMatch || urlMatch || tagMatch;
    }).toList();

    if (results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Text(
            AppLocalizations.of(context)!.noResultsFound,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      );
    }

    _prioritizeSearchBookmarks(results);

    return LayoutBuilder(
      builder: (context, constraints) {
        const horizontalPadding = AppDimensions.paddingLg * 2;
        const maxCrossAxisExtent = 200.0;
        const crossAxisSpacing = AppDimensions.gridSpacingMd;
        const desiredCardHeight = AppDimensions.gridBookmarkCardHeight;
        final contentWidth = constraints.maxWidth - horizontalPadding;
        final columnCount = (contentWidth /
                (maxCrossAxisExtent + crossAxisSpacing))
            .ceil()
            .clamp(1, 10)
            .toInt();

        return GridView.builder(
          cacheExtent: 500.0,
          clipBehavior: Clip.none,
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottomInset),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columnCount,
            crossAxisSpacing: crossAxisSpacing,
            mainAxisSpacing: AppDimensions.gridSpacingMd,
            mainAxisExtent: desiredCardHeight,
          ),
          itemCount: results.length,
          itemBuilder: (context, index) {
            final b = results[index];
            return BookmarkGridItem(
              key: ValueKey('search_bookmark_${b.id}'),
              bookmark: b,
              showCollectionPill: true,
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final collectionsAsync = ref.watch(allCollectionsProvider);
    final bookmarksAsync = ref.watch(bookmarksProvider);

    final collections = collectionsAsync.valueOrNull ?? [];
    final collectionsCount = collections.length;
    final allBookmarks = bookmarksAsync.valueOrNull ?? [];
    final bookmarksCount = allBookmarks.length;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    _ensureStats(allBookmarks);
    final pinnedCount = _pinnedCount;
    final tagsCount = _sortedTagEntries.length;

    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Pinned Search Input Row
            Container(
              color: colors.background,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 50.4,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _searchFocusNode.requestFocus(),
                        child: NeoBox(
                          padding: const EdgeInsets.only(
                            left: 10,
                            right: 8,
                          ),
                          color: colors.card,
                          borderRadius: 14.0,
                          borderWidth: 2.5,
                          shadowOffset: 2.0,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.search,
                                color: colors.textPrimary,
                                size: 21,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: TextField(
                                  controller: _searchController,
                                  focusNode: _searchFocusNode,
                                  textAlignVertical: TextAlignVertical.center,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                    contentPadding: EdgeInsets.zero,
                                    hintText: l10n.findCollectionsOrSavesHint,
                                    hintStyle: TextStyle(
                                      fontFamily: 'Gabarito',
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: colors.textMuted,
                                    ),
                                  ),
                                  style: TextStyle(
                                    fontFamily: 'Gabarito',
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                              ValueListenableBuilder<TextEditingValue>(
                                valueListenable: _searchController,
                                builder: (context, value, _) {
                                  if (value.text.isEmpty) {
                                    return const SizedBox.shrink();
                                  }
                                  return Semantics(
                                    button: true,
                                    label: 'Clear search',
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        _searchController.clear();
                                      },
                                      child: SizedBox(
                                        width: 44,
                                        height: 44,
                                        child: Center(
                                          child: Icon(Icons.close,
                                              color: colors.textPrimary, size: 20),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppDimensions.paddingMd),
                  SizedBox(
                    height: 50.4,
                    child: NeoButton(
                      onPressed: () => context.pop(),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 0,
                      ),
                      color: colors.card,
                      borderWidth: 2.5,
                      borderRadius: 14.0,
                      shadowOffset: 2.0,
                      child: Text(
                        l10n.cancel,
                        style: TextStyle(
                          fontFamily: 'Gabarito',
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Scoped Stats + Virtualized Body (only this subtree updates on search input)
            Expanded(
              child: ValueListenableBuilder<String>(
                valueListenable: _searchQueryNotifier,
                builder: (context, searchQuery, _) {
                  if (searchQuery.isNotEmpty) {
                    return _buildSearchResults(
                      allBookmarks,
                      searchQuery,
                      bottomInset,
                    );
                  }

                  final List<Widget> tabSlivers;
                  if (_selectedTab == LibraryTab.tags) {
                    tabSlivers = _buildTagsSlivers(allBookmarks);
                  } else if (_selectedTab == LibraryTab.collections) {
                    tabSlivers = _buildCollectionsSlivers(collections, l10n);
                  } else if (_selectedTab == LibraryTab.saves) {
                    tabSlivers = _buildSavesSlivers(allBookmarks);
                  } else if (_selectedTab == LibraryTab.pinned) {
                    tabSlivers = _buildPinnedSlivers();
                  } else {
                    tabSlivers = _buildOverviewSlivers(allBookmarks, l10n);
                  }

                  return Column(
                    children: [
                      Container(
                        color: colors.background,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: _buildLibraryStats(
                            collectionsCount,
                            bookmarksCount,
                            pinnedCount,
                            tagsCount,
                          ),
                        ),
                      ),
                      Expanded(
                        child: CustomScrollView(
                          cacheExtent: 800.0,
                          clipBehavior: Clip.hardEdge,
                          slivers: [
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                16,
                                0,
                                16,
                                24 + bottomInset,
                              ),
                              sliver: SliverMainAxisGroup(
                                slivers: [
                                  SliverToBoxAdapter(
                                    child: Padding(
                                      padding: const EdgeInsets.only(bottom: 14),
                                      child: _buildActiveSectionHeader(
                                        l10n,
                                        allBookmarks,
                                      ),
                                    ),
                                  ),
                                  ...tabSlivers,
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

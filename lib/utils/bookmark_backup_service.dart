import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:isar/isar.dart';
import '../models/bookmark.dart';
import '../models/collection.dart';
import '../providers/app_settings_provider.dart';
import '../repositories/isar_repository.dart';
import 'netscape_bookmark_service.dart';

/// Optional hook for in-memory test repositories during backup replacement.
abstract interface class LibraryReplaceTarget {
  Future<void> replaceLibraryData({
    required List<BookmarkCollection> collections,
    required List<Bookmark> bookmarks,
  });
}

enum BookmarkExportFormat { zip, json, html, csv }

enum BookmarkImportFormat { csv, html, json }

enum BackupRestoreFormat { zip, json }

enum BackupRestoreMode { replace, merge }

class BackupSettingsSnapshot {
  final bool? hapticFeedback;
  final bool? darkMode;
  final String? languageCode;
  final String? customHomeHeadline;
  final bool hasCustomHomeHeadline;
  final bool? newSaveReminders;

  const BackupSettingsSnapshot({
    this.hapticFeedback,
    this.darkMode,
    this.languageCode,
    this.customHomeHeadline,
    this.hasCustomHomeHeadline = false,
    this.newSaveReminders,
  });

  factory BackupSettingsSnapshot.fromAppSettings(AppSettingsState state) {
    return BackupSettingsSnapshot(
      hapticFeedback: state.hapticFeedback,
      darkMode: state.darkMode,
      languageCode: state.languageCode,
      customHomeHeadline: state.customHomeHeadline,
      hasCustomHomeHeadline: true,
      newSaveReminders: state.newSaveReminders,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (hapticFeedback != null) 'hapticFeedback': hapticFeedback,
      if (darkMode != null) 'darkMode': darkMode,
      if (languageCode != null) 'languageCode': languageCode,
      if (hasCustomHomeHeadline) 'customHomeHeadline': customHomeHeadline,
      if (newSaveReminders != null) 'newSaveReminders': newSaveReminders,
    };
  }

  factory BackupSettingsSnapshot.fromJson(Map<String, dynamic> json) {
    return BackupSettingsSnapshot(
      hapticFeedback: BookmarkBackupService._parseBoolNullable(json['hapticFeedback']),
      darkMode: BookmarkBackupService._parseBoolNullable(json['darkMode']),
      languageCode: json['languageCode'] is String ? json['languageCode'] as String : null,
      customHomeHeadline:
          json['customHomeHeadline'] is String ? json['customHomeHeadline'] as String : null,
      hasCustomHomeHeadline: json.containsKey('customHomeHeadline'),
      newSaveReminders: BookmarkBackupService._parseBoolNullable(json['newSaveReminders']),
    );
  }
}

class BackupCollectionRecord {
  final int id;
  final String name;
  final String colorHex;
  final int iconCodePoint;
  final String iconFontFamily;
  final int? parentId;
  final DateTime createdAt;

  const BackupCollectionRecord({
    required this.id,
    required this.name,
    required this.colorHex,
    required this.iconCodePoint,
    required this.iconFontFamily,
    this.parentId,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'colorHex': colorHex,
      'iconCodePoint': iconCodePoint,
      'iconFontFamily': iconFontFamily,
      'parentId': parentId,
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }
}

class BackupBookmarkRecord {
  final String url;
  final String? title;
  final String? description;
  final String notes;
  final String? imageUrl;
  final String? sourceDomain;
  final bool isRead;
  final bool isPinned;
  final DateTime createdAt;
  final List<String> tags;
  final int? collectionId;

  const BackupBookmarkRecord({
    required this.url,
    this.title,
    this.description,
    this.notes = '',
    this.imageUrl,
    this.sourceDomain,
    this.isRead = false,
    this.isPinned = false,
    required this.createdAt,
    this.tags = const [],
    this.collectionId,
  });

  Map<String, dynamic> toJson() {
    return {
      'url': url,
      'title': title,
      'description': description,
      'notes': notes,
      'imageUrl': imageUrl,
      'sourceDomain': sourceDomain,
      'isRead': isRead,
      'isPinned': isPinned,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'tags': tags,
      'collectionId': collectionId,
    };
  }
}

class BookmarkBackupPayload {
  final int schemaVersion;
  final String app;
  final DateTime exportedAt;
  final List<BackupCollectionRecord> collections;
  final List<BackupBookmarkRecord> bookmarks;
  final BackupSettingsSnapshot? settings;

  const BookmarkBackupPayload({
    this.schemaVersion = 1,
    this.app = 'save_later',
    required this.exportedAt,
    required this.collections,
    required this.bookmarks,
    this.settings,
  });

  Map<String, dynamic> toJson() {
    return {
      'schemaVersion': schemaVersion,
      'app': app,
      'exportedAt': exportedAt.toUtc().toIso8601String(),
      'collections': [for (final c in collections) c.toJson()],
      'bookmarks': [for (final b in bookmarks) b.toJson()],
      if (settings != null) 'settings': settings!.toJson(),
    };
  }
}

class ParsedBackupPackage {
  final BookmarkBackupPayload? fullBackup;
  final List<ParsedBookmarkEntry>? portableEntries;

  const ParsedBackupPackage({
    this.fullBackup,
    this.portableEntries,
  });

  bool get isFullBackup => fullBackup != null;

  int get bookmarkCount =>
      fullBackup?.bookmarks.length ?? portableEntries?.length ?? 0;

  int get collectionCount => fullBackup?.collections.length ?? 0;
}

class BackupRestoreResult {
  final int bookmarksRestored;
  final int bookmarksSkipped;
  final int collectionsRestored;
  final bool settingsRestored;
  final BackupRestoreMode mode;

  const BackupRestoreResult({
    required this.bookmarksRestored,
    required this.bookmarksSkipped,
    required this.collectionsRestored,
    required this.settingsRestored,
    required this.mode,
  });
}

class BookmarkBackupService {
  static const int currentSchemaVersion = 1;
  static const String appIdentifier = 'save_later';

  static const List<String> _defaultPalette = [
    'FFD166',
    'FF9EAA',
    '3AC19F',
    '4A90E2',
    'B19CD9',
    'F39C12',
    '2ECC71',
    'E74C3C',
  ];

  static const List<String> _csvHeaders = [
    'title',
    'url',
    'collection',
    'tags',
    'description',
    'notes',
    'isRead',
    'isPinned',
    'createdAt',
    'imageUrl',
  ];

  // --- Format Detection ---

  /// Detects bookmark import format from [fileName] extension with content fallback.
  static BookmarkImportFormat detectImportFormat({
    String? fileName,
    required String content,
  }) {
    final lower = (fileName ?? '').trim().toLowerCase();
    if (lower.endsWith('.json')) return BookmarkImportFormat.json;
    if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      return BookmarkImportFormat.html;
    }
    if (lower.endsWith('.csv')) return BookmarkImportFormat.csv;

    final trimmed = content.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return BookmarkImportFormat.json;
    }
    final upperPrefix = trimmed.substring(0, trimmed.length.clamp(0, 256)).toUpperCase();
    if (upperPrefix.contains('NETSCAPE-BOOKMARK') ||
        upperPrefix.contains('<DL') ||
        upperPrefix.contains('<HTML') ||
        upperPrefix.contains('<A ')) {
      return BookmarkImportFormat.html;
    }
    return BookmarkImportFormat.csv;
  }

  /// Detects backup restore format from [fileName] extension or PK ZIP signature.
  static BackupRestoreFormat detectRestoreFormat({
    String? fileName,
    required Uint8List bytes,
  }) {
    final lower = (fileName ?? '').trim().toLowerCase();
    if (lower.endsWith('.zip')) return BackupRestoreFormat.zip;
    if (lower.endsWith('.json')) return BackupRestoreFormat.json;

    if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      return BackupRestoreFormat.zip;
    }
    return BackupRestoreFormat.json;
  }

  /// Decodes raw file bytes as UTF-8, stripping an optional UTF-8 BOM.
  static String decodeUtf8(Uint8List bytes) {
    final decoded = utf8.decode(bytes, allowMalformed: true);
    if (decoded.startsWith('\uFEFF')) {
      return decoded.substring(1);
    }
    return decoded;
  }

  // --- Export Generators ---

  /// Generates a formatted JSON full-backup string including collections,
  /// bookmarks, and optional settings snapshot.
  static String generateBackupJson({
    required List<BookmarkCollection> collections,
    required List<Bookmark> bookmarks,
    AppSettingsState? settings,
    DateTime? exportedAt,
  }) {
    final payload = BookmarkBackupPayload(
      schemaVersion: currentSchemaVersion,
      app: appIdentifier,
      exportedAt: (exportedAt ?? DateTime.now()).toUtc(),
      collections: [
        for (final c in collections)
          BackupCollectionRecord(
            id: c.id,
            name: c.name,
            colorHex: c.colorHex,
            iconCodePoint: c.iconCodePoint,
            iconFontFamily: c.iconFontFamily,
            parentId: c.parentId,
            createdAt: c.createdAt,
          ),
      ],
      bookmarks: [
        for (final b in bookmarks)
          BackupBookmarkRecord(
            url: b.url,
            title: b.title,
            description: b.description,
            notes: b.notes,
            imageUrl: b.imageUrl,
            sourceDomain: b.sourceDomain,
            isRead: b.isRead,
            isPinned: b.isPinned,
            createdAt: b.createdAt,
            tags: List<String>.from(b.tags),
            collectionId: b.collection.value?.id,
          ),
      ],
      settings: settings != null
          ? BackupSettingsSnapshot.fromAppSettings(settings)
          : null,
    );

    return const JsonEncoder.withIndent('  ').convert(payload.toJson());
  }

  /// Generates an RFC 4180 CSV export of all bookmarks with nested folder paths.
  static String generateBookmarksCsv({
    required List<BookmarkCollection> collections,
    required List<Bookmark> bookmarks,
  }) {
    final collectionById = <int, BookmarkCollection>{
      for (final c in collections) c.id: c,
    };

    String resolvePath(int? collectionId) {
      if (collectionId == null) return '';
      final segments = <String>[];
      final visited = <int>{};
      int? currentId = collectionId;
      while (currentId != null && visited.add(currentId)) {
        final col = collectionById[currentId];
        if (col == null) break;
        segments.insert(0, col.name);
        currentId = col.parentId;
      }
      return segments.join(' / ');
    }

    final buffer = StringBuffer();
    buffer.writeln(_encodeCsvRow(_csvHeaders));

    for (final b in bookmarks) {
      final path = resolvePath(b.collection.value?.id);
      final tags = b.tags
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .join(', ');
      buffer.writeln(_encodeCsvRow([
        b.title ?? '',
        b.url,
        path,
        tags,
        b.description ?? '',
        b.notes,
        b.isRead ? 'true' : 'false',
        b.isPinned ? 'true' : 'false',
        b.createdAt.toUtc().toIso8601String(),
        b.imageUrl ?? '',
      ]));
    }

    return buffer.toString();
  }

  /// Generates a `.zip` backup archive containing `backup.json`,
  /// `bookmarks.html`, and `bookmarks.csv`.
  static Uint8List generateBackupZipBytes({
    required List<BookmarkCollection> collections,
    required List<Bookmark> bookmarks,
    AppSettingsState? settings,
    DateTime? exportedAt,
  }) {
    final jsonText = generateBackupJson(
      collections: collections,
      bookmarks: bookmarks,
      settings: settings,
      exportedAt: exportedAt,
    );
    final htmlText = NetscapeBookmarkService.generateNetscapeHtml(
      collections: collections,
      bookmarks: bookmarks,
    );
    final csvText = generateBookmarksCsv(
      collections: collections,
      bookmarks: bookmarks,
    );

    final archive = Archive();
    _addUtf8ArchiveFile(archive, 'backup.json', jsonText);
    _addUtf8ArchiveFile(archive, 'bookmarks.html', htmlText);
    _addUtf8ArchiveFile(archive, 'bookmarks.csv', csvText);

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  static void _addUtf8ArchiveFile(
    Archive archive,
    String name,
    String contents,
  ) {
    final bytes = utf8.encode(contents);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  // --- CSV Import ---

  /// Parses an RFC 4180 CSV string into [ParsedBookmarkEntry] items.
  static List<ParsedBookmarkEntry> parseCsv(String csvContent) {
    final cleaned = csvContent.startsWith('\uFEFF')
        ? csvContent.substring(1)
        : csvContent;
    final rows = parseCsvRows(cleaned);
    if (rows.length < 2) return const [];

    final headerRow = rows.first;
    final columnMap = <String, int>{};
    for (var i = 0; i < headerRow.length; i++) {
      final normalized = _normalizeHeader(headerRow[i]);
      if (normalized.isNotEmpty && !columnMap.containsKey(normalized)) {
        columnMap[normalized] = i;
      }
    }

    int? findColumn(List<String> aliases) {
      for (final alias in aliases) {
        final idx = columnMap[alias];
        if (idx != null) return idx;
      }
      return null;
    }

    final urlIdx = findColumn(['url', 'href', 'link', 'uri', 'address', 'website']);
    if (urlIdx == null) return const [];

    final titleIdx = findColumn(['title', 'name', 'label']);
    final descIdx = findColumn(['description', 'desc', 'excerpt', 'summary']);
    final notesIdx = findColumn(['notes', 'note', 'comment', 'comments']);
    final tagsIdx = findColumn(['tags', 'tag', 'keywords', 'labels']);
    final folderIdx = findColumn([
      'collection',
      'collections',
      'folder',
      'folders',
      'path',
      'category',
      'group',
    ]);
    final imageIdx = findColumn(['imageurl', 'image', 'thumbnail', 'cover', 'coverurl']);
    final readIdx = findColumn(['isread', 'read', 'archived']);
    final pinnedIdx = findColumn(['ispinned', 'pinned', 'favorite', 'starred']);
    final createdIdx = findColumn(['createdat', 'created', 'date', 'added', 'timestamp', 'time']);

    final entries = <ParsedBookmarkEntry>[];

    String? cell(List<String> row, int? idx) {
      if (idx == null || idx < 0 || idx >= row.length) return null;
      return row[idx];
    }

    for (var r = 1; r < rows.length; r++) {
      final row = rows[r];
      if (row.every((c) => c.trim().isEmpty)) continue;

      final rawUrl = (cell(row, urlIdx) ?? '').trim();
      final uri = _validateHttpUri(rawUrl);
      if (uri == null) continue;

      final rawTitle = (cell(row, titleIdx) ?? '').trim();
      final rawDesc = (cell(row, descIdx) ?? '').trim();
      final rawNotes = cell(row, notesIdx) ?? '';
      final rawTags = cell(row, tagsIdx) ?? '';
      final rawFolder = cell(row, folderIdx) ?? '';
      final rawImage = (cell(row, imageIdx) ?? '').trim();
      final isRead = _parseBool(cell(row, readIdx));
      final isPinned = _parseBool(cell(row, pinnedIdx));
      final createdAt = _parseDate(cell(row, createdIdx));

      entries.add(
        ParsedBookmarkEntry(
          url: rawUrl,
          title: rawTitle.isNotEmpty ? rawTitle : uri.host,
          createdAt: createdAt,
          tags: _splitTags(rawTags),
          description: rawDesc.isNotEmpty ? rawDesc : null,
          notes: rawNotes,
          imageUrl: rawImage.isNotEmpty ? rawImage : null,
          isPinned: isPinned,
          isRead: isRead,
          folderPath: _splitFolderPath(rawFolder),
        ),
      );
    }

    return entries;
  }

  /// Low-level RFC 4180 CSV parser supporting quoted newlines, escaped quotes
  /// (`""`), and automatic `;` delimiter fallback when `,` is absent in headers.
  static List<List<String>> parseCsvRows(String input) {
    if (input.trim().isEmpty) return const [];

    final delimiter = _detectCsvDelimiter(input);
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var atFieldStart = true;

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];

      if (inQuotes) {
        if (ch == '"') {
          final hasNextQuote = i + 1 < input.length && input[i + 1] == '"';
          if (hasNextQuote) {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
        continue;
      }

      if (atFieldStart && ch == '"') {
        inQuotes = true;
        atFieldStart = false;
      } else if (ch == delimiter) {
        currentRow.add(field.toString());
        field.clear();
        atFieldStart = true;
      } else if (ch == '\r' || ch == '\n') {
        if (ch == '\r' && i + 1 < input.length && input[i + 1] == '\n') {
          i++;
        }
        currentRow.add(field.toString());
        field.clear();
        if (currentRow.any((c) => c.isNotEmpty)) {
          rows.add(currentRow);
        }
        currentRow = <String>[];
        atFieldStart = true;
      } else {
        field.write(ch);
        atFieldStart = false;
      }
    }

    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString());
      if (currentRow.any((c) => c.isNotEmpty)) {
        rows.add(currentRow);
      }
    }

    return rows;
  }

  static String _detectCsvDelimiter(String input) {
    var firstLineEnd = input.indexOf('\n');
    if (firstLineEnd == -1) firstLineEnd = input.length;
    final header = input.substring(0, firstLineEnd);
    var commas = 0;
    var semicolons = 0;
    var inQuotes = false;
    for (var i = 0; i < header.length; i++) {
      final ch = header[i];
      if (ch == '"') {
        inQuotes = !inQuotes;
      } else if (!inQuotes) {
        if (ch == ',') commas++;
        if (ch == ';') semicolons++;
      }
    }
    if (commas == 0 && semicolons > 0) return ';';
    return ',';
  }

  static String _encodeCsvRow(List<String> values) {
    return values.map(_escapeCsvCell).join(',');
  }

  static String _escapeCsvCell(String value) {
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (!needsQuotes) return value;
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  // --- JSON Import ---

  /// Parses Save Later full backup JSON, generic JSON arrays/objects,
  /// Chrome/Chromium `Bookmarks` JSON, or Firefox bookmarks JSON into
  /// [ParsedBookmarkEntry] items.
  static List<ParsedBookmarkEntry> parseJson(String jsonContent) {
    final dynamic decoded = jsonDecode(jsonContent);
    return _entriesFromDecodedJson(decoded);
  }

  static List<ParsedBookmarkEntry> _entriesFromDecodedJson(dynamic decoded) {
    if (decoded is List) {
      // Could be Firefox tree nodes or flat bookmark objects.
      final entries = <ParsedBookmarkEntry>[];
      for (final item in decoded) {
        _collectGenericOrTreeNode(item, const [], entries);
      }
      return entries;
    }

    if (decoded is! Map<String, dynamic>) {
      return const [];
    }

    // 1. Save Later full backup JSON
    final saveLaterPayload = _tryParseFullBackupMap(decoded);
    if (saveLaterPayload != null) {
      return _entriesFromBackupPayload(saveLaterPayload);
    }

    // 2. Chrome / Chromium Bookmarks JSON
    if (decoded['roots'] is Map<String, dynamic>) {
      final roots = decoded['roots'] as Map<String, dynamic>;
      final entries = <ParsedBookmarkEntry>[];
      for (final rootValue in roots.values) {
        _collectChromeNode(rootValue, const [], entries);
      }
      return entries;
    }

    // 3. Firefox Places JSON root (has 'children')
    if (decoded['children'] is List) {
      final entries = <ParsedBookmarkEntry>[];
      _collectFirefoxNode(decoded, const [], entries, isRoot: true);
      return entries;
    }

    // 4. Generic container object { bookmarks: [...] } or { items: [...] } or { links: [...] }
    final listCandidate =
        decoded['bookmarks'] ?? decoded['items'] ?? decoded['links'];
    if (listCandidate is List) {
      final entries = <ParsedBookmarkEntry>[];
      for (final item in listCandidate) {
        _collectGenericOrTreeNode(item, const [], entries);
      }
      return entries;
    }

    // 5. Single bookmark object
    final single = _entryFromGenericMap(decoded, const []);
    return single != null ? [single] : const [];
  }

  static void _collectChromeNode(
    dynamic node,
    List<String> currentPath,
    List<ParsedBookmarkEntry> entries,
  ) {
    if (node is! Map<String, dynamic>) return;
    final type = (node['type'] as String?)?.toLowerCase();
    final rawUrl = (node['url'] as String?)?.trim() ?? '';
    final name = (node['name'] as String?)?.trim() ?? '';

    if (type == 'url' || rawUrl.isNotEmpty) {
      final uri = _validateHttpUri(rawUrl);
      if (uri != null) {
        entries.add(
          ParsedBookmarkEntry(
            url: rawUrl,
            title: name.isNotEmpty ? name : uri.host,
            createdAt: _parseChromeWebkitTime(node['date_added']),
            tags: const [],
            folderPath: List<String>.unmodifiable(currentPath),
          ),
        );
      }
      return;
    }

    final children = node['children'];
    if (children is List) {
      final cleanFolder = BookmarkCollection.sanitizeName(name);
      final nextPath = cleanFolder.isNotEmpty
          ? [...currentPath, cleanFolder]
          : currentPath;
      for (final child in children) {
        _collectChromeNode(child, nextPath, entries);
      }
    }
  }

  static void _collectFirefoxNode(
    dynamic node,
    List<String> currentPath,
    List<ParsedBookmarkEntry> entries, {
    bool isRoot = false,
  }) {
    if (node is! Map<String, dynamic>) return;
    final rawUrl = ((node['uri'] ?? node['url']) as String?)?.trim() ?? '';
    final title = (node['title'] as String?)?.trim() ?? '';
    final children = node['children'];

    if (children is List) {
      final cleanFolder = isRoot ? '' : BookmarkCollection.sanitizeName(title);
      final nextPath = cleanFolder.isNotEmpty
          ? [...currentPath, cleanFolder]
          : currentPath;
      for (final child in children) {
        _collectFirefoxNode(child, nextPath, entries);
      }
      return;
    }

    final uri = _validateHttpUri(rawUrl);
    if (uri != null) {
      final rawTags = node['tags'];
      final tags = rawTags is List
          ? rawTags.map((e) => e.toString().trim()).where((t) => t.isNotEmpty).toList()
          : _splitTags(rawTags?.toString() ?? '');
      entries.add(
        ParsedBookmarkEntry(
          url: rawUrl,
          title: title.isNotEmpty ? title : uri.host,
          createdAt: _parseFirefoxMicroseconds(node['dateAdded']),
          tags: tags,
          notes: (node['notes'] as String?) ?? '',
          folderPath: List<String>.unmodifiable(currentPath),
        ),
      );
    }
  }

  static void _collectGenericOrTreeNode(
    dynamic item,
    List<String> currentPath,
    List<ParsedBookmarkEntry> entries,
  ) {
    if (item is! Map<String, dynamic>) return;
    if (item['children'] is List) {
      _collectFirefoxNode(item, currentPath, entries);
      return;
    }
    final entry = _entryFromGenericMap(item, currentPath);
    if (entry != null) {
      entries.add(entry);
    }
  }

  static ParsedBookmarkEntry? _entryFromGenericMap(
    Map<String, dynamic> map,
    List<String> fallbackPath,
  ) {
    final rawUrl =
        ((map['url'] ?? map['href'] ?? map['link'] ?? map['uri'])?.toString() ??
                '')
            .trim();
    final uri = _validateHttpUri(rawUrl);
    if (uri == null) return null;

    final rawTitle =
        ((map['title'] ?? map['name'] ?? map['label'])?.toString() ?? '').trim();
    final rawDesc =
        ((map['description'] ?? map['desc'] ?? map['excerpt'])?.toString() ?? '')
            .trim();
    final rawNotes = (map['notes'] ?? map['note'] ?? '').toString();
    final rawImage =
        ((map['imageUrl'] ?? map['image'] ?? map['thumbnail'])?.toString() ?? '')
            .trim();

    final rawTags = map['tags'];
    final tags = rawTags is List
        ? rawTags.map((e) => e.toString().trim()).where((t) => t.isNotEmpty).toList()
        : _splitTags(rawTags?.toString() ?? '');

    final rawFolder =
        map['folderPath'] ?? map['folder'] ?? map['collection'] ?? map['path'];
    final folderPath = rawFolder is List
        ? rawFolder
            .map((e) => BookmarkCollection.sanitizeName(e.toString()))
            .where((s) => s.isNotEmpty)
            .toList()
        : (rawFolder != null && rawFolder.toString().trim().isNotEmpty
            ? _splitFolderPath(rawFolder.toString())
            : fallbackPath);

    final createdAt = _parseDate(
      map['createdAt'] ?? map['dateAdded'] ?? map['date'] ?? map['addDate'],
    );

    return ParsedBookmarkEntry(
      url: rawUrl,
      title: rawTitle.isNotEmpty ? rawTitle : uri.host,
      createdAt: createdAt,
      tags: tags,
      description: rawDesc.isNotEmpty ? rawDesc : null,
      notes: rawNotes,
      imageUrl: rawImage.isNotEmpty ? rawImage : null,
      isPinned: _parseBool(map['isPinned'] ?? map['pinned']),
      isRead: _parseBool(map['isRead'] ?? map['read']),
      folderPath: List<String>.unmodifiable(folderPath),
    );
  }

  // --- Unified Bookmark Import (CSV, HTML, JSON) ---

  /// Parses [bytes] in CSV, HTML, or JSON format (auto-detected from
  /// [fileName] and contents) and merges new bookmarks into [repository].
  static Future<BookmarkImportResult> importBookmarksFromBytes({
    required Uint8List bytes,
    String? fileName,
    required IsarRepository repository,
  }) async {
    final content = decodeUtf8(bytes);
    return importBookmarksFromString(
      content: content,
      fileName: fileName,
      repository: repository,
    );
  }

  /// Parses [content] in CSV, HTML, or JSON format and merges new bookmarks
  /// into [repository].
  static Future<BookmarkImportResult> importBookmarksFromString({
    required String content,
    String? fileName,
    required IsarRepository repository,
  }) async {
    final format = detectImportFormat(fileName: fileName, content: content);
    final List<ParsedBookmarkEntry> entries;
    switch (format) {
      case BookmarkImportFormat.html:
        entries = NetscapeBookmarkService.parseNetscapeHtml(content);
      case BookmarkImportFormat.csv:
        entries = parseCsv(content);
      case BookmarkImportFormat.json:
        entries = parseJson(content);
    }

    return NetscapeBookmarkService.importEntries(
      entries: entries,
      repository: repository,
    );
  }

  // --- Backup Restore (.zip & .json) ---

  /// Validates and parses a `.zip` or `.json` backup file BEFORE touching the
  /// local database. Throws [FormatException] if invalid or empty/unrecognized.
  static ParsedBackupPackage parseBackupBytes({
    required Uint8List bytes,
    String? fileName,
  }) {
    final format = detectRestoreFormat(fileName: fileName, bytes: bytes);
    if (format == BackupRestoreFormat.zip) {
      return _parseZipBackup(bytes);
    }
    return _parseJsonBackup(decodeUtf8(bytes));
  }

  static ParsedBackupPackage _parseZipBackup(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw FormatException('Invalid ZIP archive: $e');
    }

    final files = archive.files.where((f) => f.isFile).toList();
    if (files.isEmpty) {
      throw const FormatException('Backup ZIP archive is empty.');
    }

    ArchiveFile? findByBasename(String targetLower) {
      for (final f in files) {
        final base = _archiveBasename(f.name).toLowerCase();
        if (base == targetLower) return f;
      }
      return null;
    }

    ArchiveFile? findByExtension(List<String> extensions) {
      for (final f in files) {
        final lower = _archiveBasename(f.name).toLowerCase();
        if (extensions.any(lower.endsWith)) return f;
      }
      return null;
    }

    const maxZipEntryBytes = 50 * 1024 * 1024;
    Uint8List readZipEntryBytes(ArchiveFile file) {
      if (file.size > maxZipEntryBytes) {
        throw const FormatException('Backup archive entry exceeds maximum allowed size.');
      }
      final bytes = Uint8List.fromList(file.content);
      if (bytes.length > maxZipEntryBytes) {
        throw const FormatException('Backup archive entry exceeds maximum allowed size.');
      }
      return bytes;
    }

    final backupJson = findByBasename('backup.json') ?? findByExtension(['.json']);
    if (backupJson != null) {
      final text = decodeUtf8(readZipEntryBytes(backupJson));
      return _parseJsonBackup(text);
    }

    final htmlFile = findByExtension(['.html', '.htm']);
    if (htmlFile != null) {
      final text = decodeUtf8(readZipEntryBytes(htmlFile));
      final entries = NetscapeBookmarkService.parseNetscapeHtml(text);
      if (entries.isEmpty) {
        throw const FormatException('No valid bookmarks found in backup archive.');
      }
      return ParsedBackupPackage(portableEntries: entries);
    }

    final csvFile = findByExtension(['.csv']);
    if (csvFile != null) {
      final text = decodeUtf8(readZipEntryBytes(csvFile));
      final entries = parseCsv(text);
      if (entries.isEmpty) {
        throw const FormatException('No valid bookmarks found in backup archive.');
      }
      return ParsedBackupPackage(portableEntries: entries);
    }

    throw const FormatException('No supported backup file (.json, .html, .csv) found in ZIP archive.');
  }

  static ParsedBackupPackage _parseJsonBackup(String jsonText) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (e) {
      throw FormatException('Invalid JSON backup file: $e');
    }

    if (decoded is Map<String, dynamic>) {
      final full = _tryParseFullBackupMap(decoded);
      if (full != null) {
        return ParsedBackupPackage(fullBackup: full);
      }
    }

    final portable = _entriesFromDecodedJson(decoded);
    if (portable.isEmpty) {
      throw const FormatException('No valid bookmarks or backup data found in JSON file.');
    }
    return ParsedBackupPackage(portableEntries: portable);
  }

  static BookmarkBackupPayload? _tryParseFullBackupMap(
    Map<String, dynamic> map,
  ) {
    final hasSaveLaterMarker = map['app'] == appIdentifier ||
        map['schemaVersion'] != null ||
        map['collections'] is List;
    if (!hasSaveLaterMarker || map['bookmarks'] is! List) {
      return null;
    }

    final rawCollections = map['collections'] as List? ?? const [];
    final collections = <BackupCollectionRecord>[];
    var fallbackColId = -1;
    for (final item in rawCollections) {
      if (item is! Map<String, dynamic>) continue;
      final cleanName = BookmarkCollection.sanitizeName(
        (item['name'] ?? '').toString(),
      );
      if (cleanName.isEmpty) continue;
      final id = _parseInt(item['id']) ?? fallbackColId--;
      collections.add(
        BackupCollectionRecord(
          id: id,
          name: cleanName,
          colorHex: (item['colorHex'] as String?)?.trim().isNotEmpty == true
              ? (item['colorHex'] as String).trim()
              : _defaultPalette[collections.length % _defaultPalette.length],
          iconCodePoint:
              _parseInt(item['iconCodePoint']) ?? Icons.folder_outlined.codePoint,
          iconFontFamily: (item['iconFontFamily'] as String?)?.trim().isNotEmpty ==
                  true
              ? (item['iconFontFamily'] as String).trim()
              : kStoredIconFontFamily,
          parentId: _parseInt(item['parentId']),
          createdAt: _parseDate(item['createdAt']),
        ),
      );
    }

    final rawBookmarks = map['bookmarks'] as List;
    final bookmarks = <BackupBookmarkRecord>[];
    for (final item in rawBookmarks) {
      if (item is! Map<String, dynamic>) continue;
      final rawUrl = (item['url']?.toString() ?? '').trim();
      final uri = _validateHttpUri(rawUrl);
      if (uri == null) continue;

      final rawTitle = (item['title'] as String?)?.trim();
      final rawDesc = (item['description'] as String?)?.trim();
      final rawImage = (item['imageUrl'] as String?)?.trim();
      final rawDomain = (item['sourceDomain'] as String?)?.trim();
      final rawTags = item['tags'];
      final tags = rawTags is List
          ? rawTags.map((e) => e.toString().trim()).where((t) => t.isNotEmpty).toList()
          : _splitTags(rawTags?.toString() ?? '');

      bookmarks.add(
        BackupBookmarkRecord(
          url: rawUrl,
          title: (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : uri.host,
          description: (rawDesc != null && rawDesc.isNotEmpty) ? rawDesc : null,
          notes: (item['notes'] as String?) ?? '',
          imageUrl: (rawImage != null && rawImage.isNotEmpty) ? rawImage : null,
          sourceDomain: (rawDomain != null && rawDomain.isNotEmpty) ? rawDomain : uri.host,
          isRead: _parseBool(item['isRead']),
          isPinned: _parseBool(item['isPinned']),
          createdAt: _parseDate(item['createdAt']),
          tags: tags,
          collectionId: _parseInt(item['collectionId']),
        ),
      );
    }

    final settingsMap = map['settings'];
    final settings = settingsMap is Map<String, dynamic>
        ? BackupSettingsSnapshot.fromJson(settingsMap)
        : null;

    return BookmarkBackupPayload(
      schemaVersion: _parseInt(map['schemaVersion']) ?? currentSchemaVersion,
      app: (map['app'] as String?) ?? appIdentifier,
      exportedAt: _parseDate(map['exportedAt']),
      collections: collections,
      bookmarks: bookmarks,
      settings: settings,
    );
  }

  static List<ParsedBookmarkEntry> _entriesFromBackupPayload(
    BookmarkBackupPayload payload,
  ) {
    final byId = <int, BackupCollectionRecord>{
      for (final c in payload.collections) c.id: c,
    };

    List<String> resolvePath(int? colId) {
      if (colId == null) return const [];
      final path = <String>[];
      final visited = <int>{};
      int? currentId = colId;
      while (currentId != null && visited.add(currentId)) {
        final col = byId[currentId];
        if (col == null) break;
        path.insert(0, col.name);
        currentId = col.parentId;
      }
      return path;
    }

    return [
      for (final b in payload.bookmarks)
        ParsedBookmarkEntry(
          url: b.url,
          title: (b.title != null && b.title!.isNotEmpty)
              ? b.title!
              : (Uri.tryParse(b.url)?.host ?? b.url),
          createdAt: b.createdAt,
          tags: List<String>.from(b.tags),
          description: b.description,
          notes: b.notes,
          imageUrl: b.imageUrl,
          isPinned: b.isPinned,
          isRead: b.isRead,
          folderPath: resolvePath(b.collectionId),
        ),
    ];
  }

  /// Restores a validated [ParsedBackupPackage] into [repository] using either
  /// [BackupRestoreMode.replace] or [BackupRestoreMode.merge].
  static Future<BackupRestoreResult> restoreBackup({
    required ParsedBackupPackage package,
    required BackupRestoreMode mode,
    required IsarRepository repository,
    AppSettingsNotifier? settingsNotifier,
  }) async {
    final full = package.fullBackup;
    if (full != null) {
      if (mode == BackupRestoreMode.replace) {
        return _replaceWithFullBackup(
          payload: full,
          repository: repository,
          settingsNotifier: settingsNotifier,
        );
      }
      return _mergeWithFullBackup(
        payload: full,
        repository: repository,
      );
    }

    final portable = package.portableEntries ?? const [];
    if (mode == BackupRestoreMode.replace) {
      return _replaceWithPortableEntries(
        entries: portable,
        repository: repository,
      );
    }

    final importResult = await NetscapeBookmarkService.importEntries(
      entries: portable,
      repository: repository,
    );
    return BackupRestoreResult(
      bookmarksRestored: importResult.importedCount,
      bookmarksSkipped: importResult.skippedCount,
      collectionsRestored: importResult.collectionsCreated,
      settingsRestored: false,
      mode: mode,
    );
  }

  static Future<BackupRestoreResult> _replaceWithFullBackup({
    required BookmarkBackupPayload payload,
    required IsarRepository repository,
    AppSettingsNotifier? settingsNotifier,
  }) async {
    final collectionObjects = <int, BookmarkCollection>{};
    final collections = <BookmarkCollection>[];

    for (final rec in payload.collections) {
      final col = BookmarkCollection()
        ..id = rec.id
        ..name = rec.name
        ..colorHex = rec.colorHex
        ..iconCodePoint = rec.iconCodePoint
        ..iconFontFamily = rec.iconFontFamily
        ..parentId = rec.parentId
        ..createdAt = rec.createdAt;
      collectionObjects[rec.id] = col;
      collections.add(col);
    }

    final bookmarks = <Bookmark>[];
    for (final rec in payload.bookmarks) {
      final uri = Uri.tryParse(rec.url);
      final bookmark = Bookmark()
        ..url = rec.url
        ..title = rec.title
        ..description = rec.description
        ..notes = rec.notes
        ..imageUrl = rec.imageUrl
        ..sourceDomain = rec.sourceDomain ?? uri?.host
        ..isRead = rec.isRead
        ..isPinned = rec.isPinned
        ..createdAt = rec.createdAt
        ..tags = List<String>.from(rec.tags);
      final linkedCollection =
          rec.collectionId != null ? collectionObjects[rec.collectionId!] : null;
      if (linkedCollection != null) {
        bookmark.collection.value = linkedCollection;
      }
      bookmarks.add(bookmark);
    }

    await _replaceRepositoryLibrary(
      repository: repository,
      collections: collections,
      bookmarks: bookmarks,
    );

    var settingsRestored = false;
    final settings = payload.settings;
    if (settings != null && settingsNotifier != null) {
      await settingsNotifier.restoreFromBackup(
        hapticFeedback: settings.hapticFeedback,
        darkMode: settings.darkMode,
        languageCode: settings.languageCode,
        customHomeHeadline: settings.customHomeHeadline,
        hasCustomHomeHeadline: settings.hasCustomHomeHeadline,
        newSaveReminders: settings.newSaveReminders,
      );
      settingsRestored = true;
    }

    return BackupRestoreResult(
      bookmarksRestored: bookmarks.length,
      bookmarksSkipped: 0,
      collectionsRestored: collections.length,
      settingsRestored: settingsRestored,
      mode: BackupRestoreMode.replace,
    );
  }

  static Future<BackupRestoreResult> _mergeWithFullBackup({
    required BookmarkBackupPayload payload,
    required IsarRepository repository,
  }) async {
    final existingCollections = await repository.getAllCollections();
    final existingBookmarks = await repository.getBookmarks();
    final existingUrls = <String>{
      for (final b in existingBookmarks) b.url.trim().toLowerCase(),
    };

    final lookupByKey = <String, BookmarkCollection>{
      for (final c in existingCollections)
        _collectionKey(c.parentId, c.name): c,
    };

    final orderedBackupCols = _sortBackupCollectionsTopologically(payload.collections);
    final oldToTargetCollection = <int, BookmarkCollection>{};
    var collectionsCreated = 0;

    for (final rec in orderedBackupCols) {
      final targetParent = rec.parentId != null
          ? oldToTargetCollection[rec.parentId!]
          : null;
      final key = _collectionKey(targetParent?.id, rec.name);
      var match = lookupByKey[key];
      if (match == null) {
        match = BookmarkCollection()
          ..name = rec.name
          ..colorHex = rec.colorHex
          ..iconCodePoint = rec.iconCodePoint
          ..iconFontFamily = rec.iconFontFamily
          ..parentId = targetParent?.id
          ..createdAt = rec.createdAt;
        await repository.addCollection(match);
        lookupByKey[key] = match;
        collectionsCreated++;
      }
      oldToTargetCollection[rec.id] = match;
    }

    var restored = 0;
    var skipped = 0;
    for (final rec in payload.bookmarks) {
      final normalizedUrl = rec.url.trim().toLowerCase();
      if (existingUrls.contains(normalizedUrl)) {
        skipped++;
        continue;
      }

      final uri = Uri.tryParse(rec.url);
      final bookmark = Bookmark()
        ..url = rec.url
        ..title = rec.title
        ..description = rec.description
        ..notes = rec.notes
        ..imageUrl = rec.imageUrl
        ..sourceDomain = rec.sourceDomain ?? uri?.host
        ..isRead = rec.isRead
        ..isPinned = rec.isPinned
        ..createdAt = rec.createdAt
        ..tags = List<String>.from(rec.tags);

      final linked =
          rec.collectionId != null ? oldToTargetCollection[rec.collectionId!] : null;
      if (linked != null) {
        bookmark.collection.value = linked;
      }

      await repository.addBookmark(bookmark);
      existingUrls.add(normalizedUrl);
      restored++;
    }

    return BackupRestoreResult(
      bookmarksRestored: restored,
      bookmarksSkipped: skipped,
      collectionsRestored: collectionsCreated,
      settingsRestored: false,
      mode: BackupRestoreMode.merge,
    );
  }

  static Future<BackupRestoreResult> _replaceWithPortableEntries({
    required List<ParsedBookmarkEntry> entries,
    required IsarRepository repository,
  }) async {
    final collections = <BookmarkCollection>[];
    final collectionLookup = <String, BookmarkCollection>{};
    var syntheticColId = 1;

    BookmarkCollection? resolvePath(List<String> path) {
      BookmarkCollection? current;
      for (final raw in path) {
        final clean = BookmarkCollection.sanitizeName(raw);
        if (clean.isEmpty) continue;
        final key = _collectionKey(current?.id, clean);
        var match = collectionLookup[key];
        if (match == null) {
          match = BookmarkCollection()
            ..id = syntheticColId++
            ..name = clean
            ..colorHex = _defaultPalette[collections.length % _defaultPalette.length]
            ..iconCodePoint = Icons.folder_outlined.codePoint
            ..iconFontFamily = kStoredIconFontFamily
            ..parentId = current?.id
            ..createdAt = DateTime.now();
          collectionLookup[key] = match;
          collections.add(match);
        }
        current = match;
      }
      return current;
    }

    final seenUrls = <String>{};
    final bookmarks = <Bookmark>[];
    var skipped = 0;

    for (final entry in entries) {
      final normalizedUrl = entry.url.trim().toLowerCase();
      if (!seenUrls.add(normalizedUrl)) {
        skipped++;
        continue;
      }

      final col = resolvePath(entry.folderPath);
      final uri = Uri.tryParse(entry.url);
      final bookmark = Bookmark()
        ..url = entry.url
        ..title = entry.title
        ..description = entry.description
        ..notes = entry.notes
        ..imageUrl = entry.imageUrl
        ..sourceDomain = uri?.host
        ..createdAt = entry.createdAt
        ..tags = List<String>.from(entry.tags)
        ..isPinned = entry.isPinned
        ..isRead = entry.isRead;
      if (col != null) {
        bookmark.collection.value = col;
      }
      bookmarks.add(bookmark);
    }

    await _replaceRepositoryLibrary(
      repository: repository,
      collections: collections,
      bookmarks: bookmarks,
    );

    return BackupRestoreResult(
      bookmarksRestored: bookmarks.length,
      bookmarksSkipped: skipped,
      collectionsRestored: collections.length,
      settingsRestored: false,
      mode: BackupRestoreMode.replace,
    );
  }

  static Future<void> _replaceRepositoryLibrary({
    required IsarRepository repository,
    required List<BookmarkCollection> collections,
    required List<Bookmark> bookmarks,
  }) async {
    final orderedCollections = _sortCollectionsTopologically(collections);
    if (repository is LibraryReplaceTarget) {
      await (repository as LibraryReplaceTarget).replaceLibraryData(
        collections: orderedCollections,
        bookmarks: bookmarks,
      );
      return;
    }

    final originalIds = <BookmarkCollection, int>{
      for (final c in orderedCollections) c: c.id,
    };
    final originalParents = <BookmarkCollection, int?>{
      for (final c in orderedCollections) c: c.parentId,
    };

    final isar = await repository.db;
    await isar.writeTxn(() async {
      await isar.clear();

      final idRemap = <int, Id>{};
      for (final col in orderedCollections) {
        final oldId = originalIds[col] ?? Isar.autoIncrement;
        final oldParentId = originalParents[col];
        col.id = Isar.autoIncrement;
        col.parentId = oldParentId != null ? idRemap[oldParentId] : null;
        final assignedId = await isar.bookmarkCollections.put(col);
        col.id = assignedId;
        if (oldId != Isar.autoIncrement) {
          idRemap[oldId] = assignedId;
        }
      }

      if (bookmarks.isNotEmpty) {
        for (final b in bookmarks) {
          b.id = Isar.autoIncrement;
        }
        await isar.bookmarks.putAll(bookmarks);
        for (final b in bookmarks) {
          await b.collection.save();
        }
      }
    });
  }

  static List<BookmarkCollection> _sortCollectionsTopologically(
    List<BookmarkCollection> input,
  ) {
    final byId = <int, BookmarkCollection>{
      for (final c in input)
        if (c.id != Isar.autoIncrement) c.id: c,
    };
    final ordered = <BookmarkCollection>[];
    final visited = <BookmarkCollection>{};
    final visiting = <BookmarkCollection>{};

    void visit(BookmarkCollection col) {
      if (visited.contains(col) || visiting.contains(col)) return;
      visiting.add(col);
      final parentId = col.parentId;
      if (parentId != null && byId.containsKey(parentId)) {
        visit(byId[parentId]!);
      }
      visiting.remove(col);
      if (visited.add(col)) {
        ordered.add(col);
      }
    }

    for (final col in input) {
      visit(col);
    }
    return ordered;
  }

  // --- Utilities ---

  static List<BackupCollectionRecord> _sortBackupCollectionsTopologically(
    List<BackupCollectionRecord> input,
  ) {
    final byId = <int, BackupCollectionRecord>{
      for (final c in input) c.id: c,
    };
    final ordered = <BackupCollectionRecord>[];
    final visited = <int>{};
    final visiting = <int>{};

    void visit(BackupCollectionRecord rec) {
      if (visited.contains(rec.id) || visiting.contains(rec.id)) return;
      visiting.add(rec.id);
      if (rec.parentId != null && byId.containsKey(rec.parentId)) {
        visit(byId[rec.parentId]!);
      }
      visiting.remove(rec.id);
      if (visited.add(rec.id)) {
        ordered.add(rec);
      }
    }

    for (final rec in input) {
      visit(rec);
    }
    return ordered;
  }

  static String _archiveBasename(String path) {
    final idx = path.lastIndexOf('/');
    final backslashIdx = path.lastIndexOf('\\');
    final splitAt = idx > backslashIdx ? idx : backslashIdx;
    return splitAt >= 0 ? path.substring(splitAt + 1) : path;
  }

  static String _collectionKey(int? parentId, String name) =>
      '${parentId ?? 'root'}::${name.trim().toLowerCase()}';

  static String _normalizeHeader(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'[\s_\-]'), '');

  static Uri? _validateHttpUri(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null ||
        (uri.scheme.toLowerCase() != 'http' &&
            uri.scheme.toLowerCase() != 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  static List<String> _splitTags(String raw) {
    if (raw.trim().isEmpty) return const [];
    return raw
        .split(RegExp(r'[,;]'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
  }

  static List<String> _splitFolderPath(String raw) {
    if (raw.trim().isEmpty) return const [];
    return raw
        .split(RegExp(r'\s*(?:/|>)\s*'))
        .map(BookmarkCollection.sanitizeName)
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static int? _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static bool _parseBool(dynamic value) => _parseBoolNullable(value) ?? false;

  static bool? _parseBoolNullable(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.trim().toLowerCase();
      if (lower == 'true' || lower == '1' || lower == 'yes' || lower == 'y') {
        return true;
      }
      if (lower == 'false' || lower == '0' || lower == 'no' || lower == 'n') {
        return false;
      }
    }
    return null;
  }

  static DateTime _parseDate(dynamic value) {
    if (value is DateTime) return value;
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) {
        final parsedIso = DateTime.tryParse(trimmed);
        if (parsedIso != null) return parsedIso;
        final numeric = int.tryParse(trimmed);
        if (numeric != null && numeric > 0) {
          return _dateFromEpoch(numeric);
        }
      }
    } else if (value is num && value > 0) {
      return _dateFromEpoch(value.toInt());
    }
    return DateTime.now();
  }

  static DateTime _dateFromEpoch(int value) {
    // 10-digit values (~1.7B) are Unix seconds; 13-digit values are milliseconds;
    // 16-digit values are microseconds.
    if (value < 100000000000) {
      return DateTime.fromMillisecondsSinceEpoch(value * 1000);
    }
    if (value >= 100000000000000) {
      return DateTime.fromMicrosecondsSinceEpoch(value);
    }
    return DateTime.fromMillisecondsSinceEpoch(value);
  }

  static DateTime _parseChromeWebkitTime(dynamic value) {
    final micros = _parseInt(value);
    if (micros == null || micros <= 0) return DateTime.now();
    // Seconds between 1601-01-01 and 1970-01-01 is 11,644,473,600.
    const epochDeltaMicros = 11644473600000000;
    final unixMicros = micros - epochDeltaMicros;
    if (unixMicros <= 0) return DateTime.now();
    return DateTime.fromMicrosecondsSinceEpoch(unixMicros);
  }

  static DateTime _parseFirefoxMicroseconds(dynamic value) {
    final micros = _parseInt(value);
    if (micros == null || micros <= 0) return DateTime.now();
    if (micros > 100000000000000) {
      return DateTime.fromMicrosecondsSinceEpoch(micros);
    }
    return _dateFromEpoch(micros);
  }
}

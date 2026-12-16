import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'gemini_launcher.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final state = VocabState(prefs);

  runApp(VocabNotesApp(state: state));
}

/// Builds a smooth fade + subtle slide page transition between screens.
Route<T> buildSeamlessRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 230),
    pageBuilder: (context, animation, secondaryAnimation) => page,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      final slideTween = Tween<Offset>(
        begin: const Offset(0.035, 0.0),
        end: Offset.zero,
      ).animate(curved);

      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: slideTween,
          child: child,
        ),
      );
    },
  );
}

class _SeamlessPageTransitionsBuilder extends PageTransitionsBuilder {
  const _SeamlessPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.035, 0.0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

class VocabNotesApp extends StatelessWidget {
  final VocabState state;
  const VocabNotesApp({super.key, required this.state});

  static const _pageTransitionsTheme = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: _SeamlessPageTransitionsBuilder(),
      TargetPlatform.iOS: _SeamlessPageTransitionsBuilder(),
      TargetPlatform.linux: _SeamlessPageTransitionsBuilder(),
      TargetPlatform.macOS: _SeamlessPageTransitionsBuilder(),
      TargetPlatform.windows: _SeamlessPageTransitionsBuilder(),
    },
  );

  static final ThemeData _lightTheme = ThemeData(
    fontFamily: 'Duolingo',
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF7F7F7),
    cardColor: Colors.white,
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.black, brightness: Brightness.light),
    pageTransitionsTheme: _pageTransitionsTheme,
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFFF7F7F7),
      elevation: 0,
      scrolledUnderElevation: 0,
      iconTheme: IconThemeData(color: Colors.black),
      titleTextStyle: TextStyle(color: Colors.black, fontSize: 24, fontWeight: FontWeight.w900, fontFamily: 'Duolingo'),
    ),
    useMaterial3: true,
  );

  static final ThemeData _darkTheme = ThemeData(
    fontFamily: 'Duolingo',
    brightness: Brightness.dark,
    scaffoldBackgroundColor: const Color(0xFF121212),
    cardColor: const Color(0xFF1E1E1E),
    colorScheme: ColorScheme.fromSeed(seedColor: Colors.white, brightness: Brightness.dark),
    pageTransitionsTheme: _pageTransitionsTheme,
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF121212),
      elevation: 0,
      scrolledUnderElevation: 0,
      iconTheme: IconThemeData(color: Colors.white),
      titleTextStyle: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900, fontFamily: 'Duolingo'),
    ),
    useMaterial3: true,
  );

  @override
  Widget build(BuildContext context) {
    // Only rebuild MaterialApp when themeMode actually changes, not on every note edit.
    return ValueListenableBuilder<bool>(
      valueListenable: state.themeNotifier,
      child: LibraryScreen(state: state),
      builder: (context, isDark, homeChild) {
        return MaterialApp(
          title: 'Vocab Notes',
          debugShowCheckedModeBanner: false,
          themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
          theme: _lightTheme,
          darkTheme: _darkTheme,
          home: homeChild,
        );
      },
    );
  }
}

// --- DATA MODEL ---
class VocabNote {
  final String id;
  String word;
  String meaning;
  bool isKnown;
  DateTime dateAdded;

  VocabNote({
    required this.id,
    required this.word,
    required this.meaning,
    this.isKnown = false,
    required this.dateAdded,
  });

  bool get hasMeaning => meaning.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'word': word,
    'meaning': meaning,
    'isKnown': isKnown,
    'dateAdded': dateAdded.toIso8601String(),
  };

  static int _fallbackIdCounter = 0;

  factory VocabNote.fromJson(Map<String, dynamic> json) {
    final rawId = json['id']?.toString().trim();
    return VocabNote(
      id: (rawId != null && rawId.isNotEmpty)
          ? rawId
          : '${DateTime.now().microsecondsSinceEpoch}_${_fallbackIdCounter++}',
      word: (json['word'] ?? '').toString().trim(),
      meaning: (json['meaning'] ?? '').toString().trim(),
      isKnown: json['isKnown'] == true,
      dateAdded: json['dateAdded'] != null
          ? (DateTime.tryParse(json['dateAdded'].toString()) ?? DateTime.now())
          : DateTime.now(),
    );
  }
}

enum ExportScope { all, unknownOnly, toStudy }

enum LibraryFilter { all, unknownMeaning, toStudy, known }

class QRImportResult {
  final bool success;
  final int addedCount;
  final int updatedCount;
  final int duplicateCount;
  final String message;

  QRImportResult({
    required this.success,
    this.addedCount = 0,
    this.updatedCount = 0,
    this.duplicateCount = 0,
    required this.message,
  });
}

class ParsedImportData {
  final List<VocabNote> notes;
  final bool isJson;
  final String? formatError;

  const ParsedImportData({
    required this.notes,
    required this.isJson,
    this.formatError,
  });
}

class _ImportPlan {
  final bool success;
  final bool isJson;
  final bool replaceAll;
  final List<VocabNote> toAdd;
  final Map<VocabNote, String> updates;
  final int duplicateCount;
  final int totalParsed;
  final String message;

  const _ImportPlan({
    required this.success,
    required this.isJson,
    required this.replaceAll,
    required this.toAdd,
    required this.updates,
    required this.duplicateCount,
    required this.totalParsed,
    required this.message,
  });

  QRImportResult toResult() => QRImportResult(
    success: success,
    addedCount: toAdd.length,
    updatedCount: updates.length,
    duplicateCount: duplicateCount,
    message: message,
  );
}

// --- STATE CONTROLLER ---
class VocabState extends ChangeNotifier {
  final SharedPreferences _prefs;
  final ValueNotifier<bool> themeNotifier = ValueNotifier<bool>(false);
  List<VocabNote> notes = [];
  int _version = 0;
  int _idCounter = 0;

  VocabState(this._prefs) {
    _loadData();
  }

  bool get isDarkMode => themeNotifier.value;
  int get version => _version;

  List<VocabNote> get unknownWords =>
      notes.where((n) => n.meaning.trim().isEmpty).toList();

  String _generateId() =>
      '${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}';

  void _loadData() {
    themeNotifier.value = _prefs.getBool('theme_dark') ?? false;
    final String? data = _prefs.getString('vocab_library');
    if (data != null && data.isNotEmpty) {
      try {
        final dynamic decoded = json.decode(data);
        if (decoded is List) {
          notes = decoded
              .whereType<Map>()
              .map((e) => VocabNote.fromJson(Map<String, dynamic>.from(e)))
              .where((n) => n.word.isNotEmpty)
              .toList();
        }
      } catch (e) {
        debugPrint("Error loading saved notes: $e");
        notes = [];
      }
    }
    _version++;
    notifyListeners();
  }

  void _saveNotes() {
    _version++;
    _prefs.setString('vocab_library', json.encode(notes.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  @override
  void dispose() {
    themeNotifier.dispose();
    super.dispose();
  }

  List<VocabNote> notesForScope(ExportScope scope) {
    switch (scope) {
      case ExportScope.all:
        return notes;
      case ExportScope.unknownOnly:
        return notes.where((n) => n.meaning.trim().isEmpty).toList();
      case ExportScope.toStudy:
        return notes.where((n) => !n.isKnown).toList();
    }
  }

  String get exportedJson => exportFormatted(asJson: true, prettyJson: true);

  String get minifiedJson => exportFormatted(asJson: true, prettyJson: false);

  String exportFormatted({
    required bool asJson,
    bool prettyJson = true,
    ExportScope scope = ExportScope.all,
  }) {
    final target = notesForScope(scope);
    if (asJson) {
      final list = target.map((e) => e.toJson()).toList();
      if (prettyJson) {
        return const JsonEncoder.withIndent('  ').convert(list);
      }
      return json.encode(list);
    }

    return target
        .map((n) => n.meaning.trim().isEmpty ? n.word : '${n.word} - ${n.meaning}')
        .join('\n');
  }

  /// Builds a strict Gemini prompt so output copies cleanly as `word - meaning`.
  static String buildGeminiPrompt(List<String> words) {
    final cleaned = <String>[];
    final seen = <String>{};
    for (final w in words) {
      final trimmed = w.trim();
      final key = trimmed.toLowerCase();
      if (trimmed.isEmpty || !seen.add(key)) continue;
      cleaned.add(trimmed);
    }

    final buffer = StringBuffer()
      ..writeln('Look up clear, accurate, concise meanings for these vocabulary words.')
      ..writeln()
      ..writeln('STRICT OUTPUT RULES:')
      ..writeln('1. Output ONLY inside a single plain text code block with no intro, no outro, and no extra explanation.')
      ..writeln('2. Put exactly one entry per line in this exact format:')
      ..writeln('word - concise meaning')
      ..writeln('3. Always use " - " (space, hyphen, space) as the separator.')
      ..writeln('4. Keep each word on the left spelled exactly as given below.')
      ..writeln('5. Keep each meaning short (1 clear phrase or sentence) with NO numbering, NO bullet points, NO markdown bold (**), and NO line breaks inside a meaning.')
      ..writeln()
      ..writeln('Example:')
      ..writeln('ephemeral - lasting for a very short time')
      ..writeln('ubiquitous - present, appearing, or found everywhere')
      ..writeln()
      ..writeln('Words:');
    for (final word in cleaned) {
      buffer.writeln(word);
    }
    return buffer.toString().trimRight();
  }

  static String _stripOuterCodeFence(String text) {
    var trimmed = text.trim();
    if (!trimmed.startsWith('```')) return trimmed;
    final lines = trimmed.split(RegExp(r'\r?\n'));
    if (lines.length >= 2 && lines.first.trim().startsWith('```')) {
      lines.removeAt(0);
      if (lines.isNotEmpty && lines.last.trim() == '```') {
        lines.removeLast();
      }
      trimmed = lines.join('\n').trim();
    }
    return trimmed;
  }

  static String _stripMarkdownTokens(String value) {
    var result = value.trim();
    const wrappers = ['**', '__', '`'];
    for (final token in wrappers) {
      if (result.length > token.length * 2 &&
          result.startsWith(token) &&
          result.endsWith(token)) {
        result = result.substring(token.length, result.length - token.length).trim();
      }
    }
    return result;
  }

  static ({String word, String meaning}) _parseWordMeaningLine(String rawLine) {
    var line = rawLine.trim();
    // Strip optional list numbering (`1. `, `2) `) and bullet markers (`- `, `* `, `• `).
    line = line.replaceFirst(RegExp(r'^\d+[.)]\s+'), '');
    line = line.replaceFirst(RegExp(r'^[-*•]\s+'), '').trim();
    if (line.isEmpty) return (word: '', meaning: '');

    const spacedSeparators = [' — ', ' – ', ' - ', ' : ', ' = '];
    for (final sep in spacedSeparators) {
      final idx = line.indexOf(sep);
      if (idx != -1) {
        return (
          word: _stripMarkdownTokens(line.substring(0, idx)),
          meaning: _stripMarkdownTokens(line.substring(idx + sep.length)),
        );
      }
    }

    // Match unspaced `:` / `=` or one-sided spaced hyphens without splitting hyphenated words like `well-known`.
    final compactSep = RegExp(r'[:=]|\s+-|-\s+').firstMatch(line);
    if (compactSep != null) {
      return (
        word: _stripMarkdownTokens(line.substring(0, compactSep.start)),
        meaning: _stripMarkdownTokens(line.substring(compactSep.end)),
      );
    }

    return (word: _stripMarkdownTokens(line), meaning: '');
  }

  /// Parses either JSON (`[...]` / `{...}`) or `word - meaning` text lines.
  ParsedImportData parseNotesInput(String rawInput) {
    final cleaned = _stripOuterCodeFence(rawInput);
    if (cleaned.isEmpty) {
      return const ParsedImportData(notes: [], isJson: false);
    }

    if (cleaned.startsWith('[') || cleaned.startsWith('{')) {
      try {
        final dynamic decoded = json.decode(cleaned);
        final List<dynamic> list;
        if (decoded is List) {
          list = decoded;
        } else if (decoded is Map) {
          list = [decoded];
        } else {
          return const ParsedImportData(
            notes: [],
            isJson: true,
            formatError: 'Invalid JSON structure.',
          );
        }

        final parsed = list
            .whereType<Map>()
            .map((e) => VocabNote.fromJson(Map<String, dynamic>.from(e)))
            .where((n) => n.word.trim().isNotEmpty)
            .toList();
        return ParsedImportData(notes: parsed, isJson: true);
      } catch (e) {
        debugPrint("Error parsing JSON input: $e");
        return const ParsedImportData(
          notes: [],
          isJson: true,
          formatError: 'Invalid JSON data!',
        );
      }
    }

    final lines = cleaned.split(RegExp(r'\r?\n'));
    final parsed = <VocabNote>[];
    final now = DateTime.now();

    for (final rawLine in lines) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty || trimmed.startsWith('```')) continue;

      final pair = _parseWordMeaningLine(trimmed);
      if (pair.word.isEmpty) continue;

      parsed.add(VocabNote(
        id: _generateId(),
        word: pair.word,
        meaning: pair.meaning,
        dateAdded: now,
      ));
    }

    return ParsedImportData(notes: parsed, isJson: false);
  }

  _ImportPlan _planImport(
    String rawInput, {
    required bool replaceAll,
    required bool updateEmptyMeanings,
    required bool strictJsonOnly,
  }) {
    final parsedData = parseNotesInput(rawInput);
    if (parsedData.formatError != null || (strictJsonOnly && !parsedData.isJson)) {
      return _ImportPlan(
        success: false,
        isJson: parsedData.isJson,
        replaceAll: replaceAll,
        toAdd: const [],
        updates: const {},
        duplicateCount: 0,
        totalParsed: 0,
        message: strictJsonOnly ? 'Invalid QR Data!' : (parsedData.formatError ?? 'Invalid format!'),
      );
    }

    final importedNotes = parsedData.notes;
    if (importedNotes.isEmpty) {
      return _ImportPlan(
        success: !replaceAll,
        isJson: parsedData.isJson,
        replaceAll: false,
        toAdd: const [],
        updates: const {},
        duplicateCount: 0,
        totalParsed: 0,
        message: strictJsonOnly
            ? 'No words found in QR code.'
            : (replaceAll ? 'Cannot replace library with 0 words.' : 'No words found to import.'),
      );
    }

    final List<VocabNote> toAdd = [];
    final Map<VocabNote, String> updates = {};
    int duplicateCount = 0;

    if (replaceAll) {
      final seenWords = <String, VocabNote>{};
      final seenIds = <String>{};
      for (final note in importedNotes) {
        final key = note.word.trim().toLowerCase();
        if (key.isEmpty) continue;
        if (seenWords.containsKey(key) || seenIds.contains(note.id)) {
          if (updateEmptyMeanings &&
              seenWords.containsKey(key) &&
              seenWords[key]!.meaning.trim().isEmpty &&
              note.meaning.trim().isNotEmpty) {
            seenWords[key]!.meaning = note.meaning.trim();
          }
          duplicateCount++;
        } else {
          seenWords[key] = note;
          seenIds.add(note.id);
          toAdd.add(note);
        }
      }
      return _ImportPlan(
        success: true,
        isJson: parsedData.isJson,
        replaceAll: true,
        toAdd: toAdd,
        updates: const {},
        duplicateCount: duplicateCount,
        totalParsed: importedNotes.length,
        message: 'Library replaced with ${toAdd.length} word${toAdd.length == 1 ? '' : 's'}.',
      );
    }

    final existingByWord = <String, VocabNote>{};
    final existingIds = <String>{};
    for (final existing in notes) {
      existingByWord.putIfAbsent(existing.word.trim().toLowerCase(), () => existing);
      existingIds.add(existing.id);
    }

    final seenIncoming = <String, VocabNote>{};
    for (final note in importedNotes) {
      final cleanWord = note.word.trim().toLowerCase();
      if (cleanWord.isEmpty) continue;

      final existing = existingByWord[cleanWord];
      if (existing != null) {
        final canFillMeaning = updateEmptyMeanings &&
            existing.meaning.trim().isEmpty &&
            note.meaning.trim().isNotEmpty &&
            !updates.containsKey(existing);
        if (canFillMeaning) {
          updates[existing] = note.meaning.trim();
        } else {
          duplicateCount++;
        }
        continue;
      }

      if (existingIds.contains(note.id)) {
        duplicateCount++;
        continue;
      }

      final queued = seenIncoming[cleanWord];
      if (queued != null) {
        if (updateEmptyMeanings &&
            queued.meaning.trim().isEmpty &&
            note.meaning.trim().isNotEmpty) {
          queued.meaning = note.meaning.trim();
        }
        duplicateCount++;
        continue;
      }

      seenIncoming[cleanWord] = note;
      existingIds.add(note.id);
      toAdd.add(note);
    }

    final added = toAdd.length;
    final updated = updates.length;
    final String message;
    if (added == 0 && updated == 0 && duplicateCount > 0) {
      message = 'Duplicate word${duplicateCount > 1 ? 's' : ''} rejected. No copies added.';
    } else if (added == 0 && updated == 0) {
      message = 'No new words to import.';
    } else {
      final parts = <String>[];
      if (added > 0) parts.add('$added added');
      if (updated > 0) parts.add('$updated meaning${updated > 1 ? 's' : ''} filled');
      if (duplicateCount > 0) parts.add('$duplicateCount duplicate${duplicateCount > 1 ? 's' : ''} rejected');
      message = strictJsonOnly && updated == 0 && duplicateCount == 0
          ? 'QR Data Imported! ($added word${added > 1 ? 's' : ''})'
          : 'Imported: ${parts.join(', ')}';
    }

    return _ImportPlan(
      success: true,
      isJson: parsedData.isJson,
      replaceAll: false,
      toAdd: toAdd,
      updates: updates,
      duplicateCount: duplicateCount,
      totalParsed: importedNotes.length,
      message: message,
    );
  }

  QRImportResult previewImport(
    String rawInput, {
    bool replaceAll = false,
    bool updateEmptyMeanings = true,
  }) {
    return _planImport(
      rawInput,
      replaceAll: replaceAll,
      updateEmptyMeanings: updateEmptyMeanings,
      strictJsonOnly: false,
    ).toResult();
  }

  Future<QRImportResult> importLibrary(
    String rawInput, {
    bool replaceAll = false,
    bool updateEmptyMeanings = true,
  }) async {
    final plan = _planImport(
      rawInput,
      replaceAll: replaceAll,
      updateEmptyMeanings: updateEmptyMeanings,
      strictJsonOnly: false,
    );
    if (!plan.success) return plan.toResult();

    if (plan.replaceAll && plan.toAdd.isNotEmpty) {
      notes = List<VocabNote>.from(plan.toAdd);
      _saveNotes();
    } else if (plan.toAdd.isNotEmpty || plan.updates.isNotEmpty) {
      for (final entry in plan.updates.entries) {
        entry.key.meaning = entry.value;
      }
      if (plan.toAdd.isNotEmpty) {
        notes.insertAll(0, plan.toAdd);
      }
      _saveNotes();
    }
    return plan.toResult();
  }

  /// Strict QR import: accepts JSON payloads only and rejects all duplicate words.
  Future<QRImportResult> importQrData(String rawData) async {
    try {
      final dynamic decoded = json.decode(rawData);
      if (decoded is! List && decoded is! Map) {
        return QRImportResult(success: false, message: 'Invalid QR Data!');
      }
    } catch (e) {
      debugPrint("Error importing QR data: $e");
      return QRImportResult(success: false, message: 'Invalid QR Data!');
    }

    final plan = _planImport(
      rawData,
      replaceAll: false,
      updateEmptyMeanings: false,
      strictJsonOnly: true,
    );
    if (!plan.success) return plan.toResult();

    if (plan.toAdd.isNotEmpty) {
      notes.insertAll(0, plan.toAdd);
      _saveNotes();
    }

    if (plan.toAdd.isNotEmpty && plan.duplicateCount > 0) {
      return QRImportResult(
        success: true,
        addedCount: plan.toAdd.length,
        duplicateCount: plan.duplicateCount,
        message: 'Imported ${plan.toAdd.length} new word${plan.toAdd.length > 1 ? 's' : ''} (${plan.duplicateCount} duplicate${plan.duplicateCount > 1 ? 's' : ''} rejected)',
      );
    }
    return plan.toResult();
  }

  Future<bool> importJson(String jsonString) async {
    final result = await importQrData(jsonString);
    return result.success;
  }

  void toggleTheme() {
    themeNotifier.value = !themeNotifier.value;
    _prefs.setBool('theme_dark', themeNotifier.value);
    notifyListeners();
  }

  void addSingle(String word, String meaning, {bool isKnown = false}) {
    final trimmedWord = word.trim();
    if (trimmedWord.isEmpty) return;

    notes.insert(0, VocabNote(
      id: _generateId(),
      word: trimmedWord,
      meaning: meaning.trim(),
      isKnown: isKnown,
      dateAdded: DateTime.now(),
    ));
    _saveNotes();
  }

  void updateNote(String id, String newWord, String newMeaning, {bool? isKnown}) {
    final index = notes.indexWhere((n) => n.id == id);
    if (index != -1) {
      notes[index].word = newWord.trim();
      notes[index].meaning = newMeaning.trim();
      if (isKnown != null) {
        notes[index].isKnown = isKnown;
      }
      _saveNotes();
    }
  }

  void deleteNote(String id) {
    notes.removeWhere((n) => n.id == id);
    _saveNotes();
  }

  // Multi-delete support
  void deleteNotes(Set<String> ids) {
    notes.removeWhere((n) => ids.contains(n.id));
    _saveNotes();
  }

  QRImportResult addBatch(String bulkText) {
    final plan = _planImport(
      bulkText,
      replaceAll: false,
      updateEmptyMeanings: true,
      strictJsonOnly: false,
    );
    if (!plan.success) return plan.toResult();

    if (plan.toAdd.isNotEmpty || plan.updates.isNotEmpty) {
      for (final entry in plan.updates.entries) {
        entry.key.meaning = entry.value;
      }
      if (plan.toAdd.isNotEmpty) {
        notes.insertAll(0, plan.toAdd);
      }
      _saveNotes();
    }
    return plan.toResult();
  }
}

// --- MAIN LIBRARY SCREEN (HOME) ---
class LibraryScreen extends StatefulWidget {
  final VocabState state;
  const LibraryScreen({super.key, required this.state});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String searchQuery = '';
  LibraryFilter _activeFilter = LibraryFilter.all;

  // Selection mode variables
  bool isSelectionMode = false;
  Set<String> selectedIds = {};

  // Cached filter results to avoid re-scanning large lists on unrelated UI updates
  int _cachedVersion = -1;
  String _cachedQuery = '';
  LibraryFilter _cachedFilter = LibraryFilter.all;
  List<VocabNote> _cachedFilteredNotes = const [];
  int _cachedUnknownCount = 0;
  int _cachedToStudyCount = 0;
  int _cachedKnownCount = 0;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _refreshFilteredCache() {
    if (_cachedVersion == widget.state.version &&
        _cachedQuery == searchQuery &&
        _cachedFilter == _activeFilter) {
      return;
    }

    int unknown = 0;
    int toStudy = 0;
    int known = 0;
    final filtered = <VocabNote>[];

    for (final note in widget.state.notes) {
      final hasMeaning = note.hasMeaning;
      if (!hasMeaning) unknown++;
      if (note.isKnown) {
        known++;
      } else {
        toStudy++;
      }

      bool matchesFilter = true;
      switch (_activeFilter) {
        case LibraryFilter.all:
          matchesFilter = true;
          break;
        case LibraryFilter.unknownMeaning:
          matchesFilter = !hasMeaning;
          break;
        case LibraryFilter.toStudy:
          matchesFilter = !note.isKnown;
          break;
        case LibraryFilter.known:
          matchesFilter = note.isKnown;
          break;
      }
      if (!matchesFilter) continue;

      if (searchQuery.isEmpty ||
          note.word.toLowerCase().contains(searchQuery) ||
          note.meaning.toLowerCase().contains(searchQuery)) {
        filtered.add(note);
      }
    }

    _cachedVersion = widget.state.version;
    _cachedQuery = searchQuery;
    _cachedFilter = _activeFilter;
    _cachedFilteredNotes = filtered;
    _cachedUnknownCount = unknown;
    _cachedToStudyCount = toStudy;
    _cachedKnownCount = known;
  }

  void _toggleSelection(String id) {
    setState(() {
      if (selectedIds.contains(id)) {
        selectedIds.remove(id);
        if (selectedIds.isEmpty) isSelectionMode = false;
      } else {
        selectedIds.add(id);
      }
    });
  }

  Widget _buildStaggeredGrid(List<VocabNote> filteredNotes) {
    if (filteredNotes.isEmpty) {
      final emptyMsg = widget.state.notes.isEmpty
          ? "Your library is empty.\nTap + to add some words!"
          : (_activeFilter == LibraryFilter.unknownMeaning && searchQuery.isEmpty
              ? "All words have meanings!"
              : "No words found.");
      return Center(
        child: Text(
          emptyMsg,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.grey, fontSize: 16),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      addAutomaticKeepAlives: false,
      itemCount: (filteredNotes.length / 2).ceil(),
      itemBuilder: (context, index) {
        final int firstIndex = index * 2;
        final int secondIndex = firstIndex + 1;

        Widget buildCard(VocabNote note) {
          return NoteCard(
            key: ValueKey(note.id),
            note: note,
            state: widget.state,
            isSelectionMode: isSelectionMode,
            isSelected: selectedIds.contains(note.id),
            onTap: () {
              if (isSelectionMode) {
                _toggleSelection(note.id);
              } else {
                Navigator.push(
                  context,
                  buildSeamlessRoute(AddNoteScreen(state: widget.state, existingNote: note)),
                );
              }
            },
            onLongPress: () {
              if (!isSelectionMode) {
                setState(() {
                  isSelectionMode = true;
                  selectedIds.add(note.id);
                });
              }
            },
          );
        }

        return Row(
          key: ValueKey('row_${filteredNotes[firstIndex].id}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: buildCard(filteredNotes[firstIndex])),
            Expanded(
              child: secondIndex < filteredNotes.length
                  ? buildCard(filteredNotes[secondIndex])
                  : const SizedBox(),
            ),
          ],
        );
      },
    );
  }

  void _launchQuiz(BuildContext context) {
    final eligibleWords = widget.state.notes
        .where((note) => !note.isKnown && note.hasMeaning)
        .toList();
    if (eligibleWords.length < 4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least 4 unmarked words with meanings to play the quiz!'),
        ),
      );
      return;
    }
    Navigator.push(
      context,
      buildSeamlessRoute(MultipleChoiceQuizScreen(state: widget.state)),
    );
  }

  void _openUnknownWordsScreen() {
    Navigator.push(
      context,
      buildSeamlessRoute(UnknownWordsScreen(state: widget.state)),
    );
  }

  void _openImportExportScreen({int initialTab = 0}) {
    Navigator.push(
      context,
      buildSeamlessRoute(ImportExportScreen(state: widget.state, initialTab: initialTab)),
    );
  }

  Widget _buildFilterChip(String label, LibraryFilter filter, {bool highlight = false}) {
    final isDark = widget.state.isDarkMode;
    final selected = _activeFilter == filter;
    final activeBg = highlight && !selected
        ? Colors.orange.withValues(alpha: isDark ? 0.25 : 0.14)
        : (selected ? (isDark ? Colors.white : Colors.black) : (isDark ? Colors.grey.shade900 : Colors.grey.shade200));
    final textColor = selected
        ? (isDark ? Colors.black : Colors.white)
        : (highlight ? Colors.orange.shade700 : (isDark ? Colors.grey.shade300 : Colors.black87));

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => setState(() => _activeFilter = filter),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: activeBg,
            borderRadius: BorderRadius.circular(20),
            border: highlight && !selected
                ? Border.all(color: Colors.orange.withValues(alpha: 0.5))
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        _refreshFilteredCache();
        final isDark = widget.state.isDarkMode;
        final iconColor = isDark ? Colors.white : Colors.black;
        final filteredNotes = _cachedFilteredNotes;

        // Prune any stale selection IDs if notes were deleted from another screen
        if (selectedIds.isNotEmpty) {
          final validIds = widget.state.notes.map((e) => e.id).toSet();
          selectedIds.retainAll(validIds);
          if (selectedIds.isEmpty && isSelectionMode) {
            isSelectionMode = false;
          }
        }

        return Scaffold(
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(kToolbarHeight),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: isSelectionMode
                  ? AppBar(
                      key: const ValueKey('selection_appbar'),
                      leading: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          isSelectionMode = false;
                          selectedIds.clear();
                        }),
                      ),
                      title: Text('${selectedIds.length} Selected'),
                      actions: [
                        IconButton(
                          icon: const Icon(Icons.select_all),
                          tooltip: 'Select All',
                          onPressed: () {
                            setState(() {
                              final visibleIds = filteredNotes.map((e) => e.id).toSet();
                              if (visibleIds.isNotEmpty && selectedIds.containsAll(visibleIds)) {
                                selectedIds.removeAll(visibleIds);
                                if (selectedIds.isEmpty) isSelectionMode = false;
                              } else {
                                selectedIds.addAll(visibleIds);
                              }
                            });
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete, color: Colors.redAccent),
                          tooltip: 'Delete Selected',
                          onPressed: selectedIds.isEmpty
                              ? null
                              : () async {
                                  final confirm = await showDialog<bool>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      title: const Text('Delete Notes?'),
                                      content: Text('Are you sure you want to delete ${selectedIds.length} notes?'),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                        TextButton(
                                          onPressed: () => Navigator.pop(ctx, true),
                                          child: const Text('Delete', style: TextStyle(color: Colors.red)),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (confirm == true && mounted) {
                                    widget.state.deleteNotes(selectedIds);
                                    setState(() {
                                      isSelectionMode = false;
                                      selectedIds.clear();
                                    });
                                  }
                                },
                        ),
                        const SizedBox(width: 8),
                      ],
                    )
                  : AppBar(
                      key: const ValueKey('normal_appbar'),
                      title: const Text('My Library'),
                      actions: [
                        if (_cachedUnknownCount > 0)
                          IconButton(
                            tooltip: 'Group Empty-Meaning Words & Ask Gemini',
                            onPressed: _openUnknownWordsScreen,
                            icon: Badge.count(
                              count: _cachedUnknownCount,
                              backgroundColor: Colors.orange,
                              child: Icon(Icons.auto_awesome, color: iconColor),
                            ),
                          ),
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.settings),
                          tooltip: 'Tools & Settings',
                          onSelected: (String choice) async {
                            switch (choice) {
                              case 'theme':
                                widget.state.toggleTheme();
                                break;
                              case 'flashcards':
                                if (widget.state.notes.isEmpty) return;
                                Navigator.push(
                                  context,
                                  buildSeamlessRoute(FlashcardScreen(state: widget.state)),
                                );
                                break;
                              case 'quiz':
                                _launchQuiz(context);
                                break;
                              case 'unknown_gemini':
                                _openUnknownWordsScreen();
                                break;
                              case 'import_export':
                                _openImportExportScreen(initialTab: 0);
                                break;
                              case 'export':
                                if (widget.state.notes.isEmpty) return;
                                await Clipboard.setData(ClipboardData(text: widget.state.exportedJson));
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Library JSON copied!'), backgroundColor: Colors.green),
                                );
                                break;
                              case 'import':
                                _openImportExportScreen(initialTab: 1);
                                break;
                              case 'qr_export_all':
                                if (widget.state.notes.isEmpty) return;
                                Navigator.push(
                                  context,
                                  buildSeamlessRoute(QRExportScreen(payload: widget.state.minifiedJson)),
                                );
                                break;
                              case 'qr_scan':
                                final String? result = await Navigator.push(
                                  context,
                                  buildSeamlessRoute(const QRScannerScreen()),
                                );
                                if (result != null && context.mounted) {
                                  final importResult = await widget.state.importQrData(result);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(importResult.message),
                                      backgroundColor: !importResult.success
                                          ? Colors.red
                                          : (importResult.addedCount > 0 ? Colors.green : Colors.orange),
                                    ),
                                  );
                                }
                                break;
                            }
                          },
                          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                            PopupMenuItem<String>(
                              value: 'theme',
                              child: Row(children: [
                                Icon(isDark ? Icons.light_mode : Icons.dark_mode, color: iconColor),
                                const SizedBox(width: 12),
                                const Text('Toggle Theme'),
                              ]),
                            ),
                            PopupMenuItem<String>(
                              value: 'flashcards',
                              child: Row(children: [
                                Icon(Icons.style_outlined, color: iconColor),
                                const SizedBox(width: 12),
                                const Text('Flashcards'),
                              ]),
                            ),
                            PopupMenuItem<String>(
                              value: 'quiz',
                              child: Row(children: [
                                Icon(Icons.quiz_outlined, color: iconColor),
                                const SizedBox(width: 12),
                                const Text('Multiple Choice Quiz'),
                              ]),
                            ),
                            PopupMenuItem<String>(
                              value: 'unknown_gemini',
                              child: Row(children: [
                                Icon(Icons.auto_awesome, color: Colors.orange.shade600),
                                const SizedBox(width: 12),
                                Text('Ask Gemini ($_cachedUnknownCount empty)'),
                              ]),
                            ),
                            const PopupMenuDivider(),
                            PopupMenuItem<String>(
                              value: 'import_export',
                              child: Row(children: [
                                Icon(Icons.import_export, color: iconColor),
                                const SizedBox(width: 12),
                                const Text('Import / Export Library'),
                              ]),
                            ),
                            PopupMenuItem<String>(
                              value: 'export',
                              child: Row(children: [
                                Icon(Icons.copy_all, color: iconColor),
                                const SizedBox(width: 12),
                                const Text('Quick Copy JSON'),
                              ]),
                            ),
                            PopupMenuItem<String>(
                              value: 'import',
                              child: Row(children: [
                                Icon(Icons.paste, color: iconColor),
                                const SizedBox(width: 12),
                                const Text('Import JSON / Text'),
                              ]),
                            ),
                            const PopupMenuDivider(),
                            PopupMenuItem<String>(
                              value: 'qr_export_all',
                              child: Row(children: [
                                Icon(Icons.qr_code_2, color: iconColor),
                                const SizedBox(width: 12),
                                const Text('Show All as QR'),
                              ]),
                            ),
                            PopupMenuItem<String>(
                              value: 'qr_scan',
                              child: Row(children: [
                                Icon(Icons.qr_code_scanner, color: iconColor),
                                const SizedBox(width: 12),
                                const Text('Scan QR Code'),
                              ]),
                            ),
                          ],
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
            ),
          ),
          floatingActionButton: isSelectionMode
              ? null
              : FloatingActionButton(
                  backgroundColor: isDark ? Colors.white : Colors.black,
                  foregroundColor: isDark ? Colors.black : Colors.white,
                  onPressed: () {
                    Navigator.push(
                      context,
                      buildSeamlessRoute(AddNoteScreen(state: widget.state)),
                    );
                  },
                  child: const Icon(Icons.add),
                ),
          body: Column(
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: isSelectionMode
                    ? const SizedBox.shrink()
                    : Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                            child: TextField(
                              controller: _searchCtrl,
                              decoration: InputDecoration(
                                hintText: 'Search notes...',
                                prefixIcon: const Icon(Icons.search, color: Colors.grey),
                                suffixIcon: searchQuery.isEmpty
                                    ? null
                                    : IconButton(
                                        icon: const Icon(Icons.clear, color: Colors.grey),
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          setState(() => searchQuery = '');
                                        },
                                      ),
                                filled: true,
                                fillColor: isDark ? Colors.grey.shade900 : Colors.grey.shade200,
                                contentPadding: EdgeInsets.zero,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(30),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              onChanged: (val) => setState(() => searchQuery = val.trim().toLowerCase()),
                            ),
                          ),
                          if (widget.state.notes.isNotEmpty)
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: Row(
                                children: [
                                  _buildFilterChip('All (${widget.state.notes.length})', LibraryFilter.all),
                                  _buildFilterChip(
                                    'No Meaning ($_cachedUnknownCount)',
                                    LibraryFilter.unknownMeaning,
                                    highlight: _cachedUnknownCount > 0,
                                  ),
                                  _buildFilterChip('To Study ($_cachedToStudyCount)', LibraryFilter.toStudy),
                                  _buildFilterChip('Known ($_cachedKnownCount)', LibraryFilter.known),
                                ],
                              ),
                            ),
                          if (_activeFilter == LibraryFilter.unknownMeaning && _cachedUnknownCount > 0)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                              child: Material(
                                color: Colors.orange.withValues(alpha: isDark ? 0.18 : 0.12),
                                borderRadius: BorderRadius.circular(14),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: _openUnknownWordsScreen,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    child: Row(
                                      children: [
                                        Icon(Icons.auto_awesome, color: Colors.orange.shade700, size: 20),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'Look up $_cachedUnknownCount unknown word${_cachedUnknownCount > 1 ? 's' : ''} in Gemini (1 click)',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13,
                                              color: isDark ? Colors.orange.shade200 : Colors.orange.shade900,
                                            ),
                                          ),
                                        ),
                                        Icon(Icons.arrow_forward_ios, size: 14, color: Colors.orange.shade700),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              Expanded(child: _buildStaggeredGrid(filteredNotes)),
            ],
          ),
        );
      },
    );
  }
}

// --- NOTE CARD WIDGET ---
class NoteCard extends StatelessWidget {
  final VocabNote note;
  final VocabState state;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const NoteCard({
    super.key,
    required this.note,
    required this.state,
    required this.isSelectionMode,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        width: double.infinity,
        margin: const EdgeInsets.all(4),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isSelected ? Colors.blue.withValues(alpha: 0.15) : theme.cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? Colors.blue
                : (state.isDarkMode ? Colors.grey.shade800 : Colors.grey.shade300),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 4, offset: const Offset(0, 2))
          ],
        ),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        note.word,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: isSelected ? Colors.blue : theme.textTheme.bodyLarge?.color,
                        ),
                      ),
                    ),
                    if (note.isKnown)
                      Container(
                        margin: const EdgeInsets.only(left: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.green.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text('Known', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
                      ),
                  ],
                ),
                if (note.hasMeaning) ...[
                  const SizedBox(height: 8),
                  Text(
                    note.meaning,
                    style: TextStyle(fontSize: 14, color: state.isDarkMode ? Colors.grey.shade400 : Colors.black54),
                  ),
                ] else ...[
                  const SizedBox(height: 6),
                  Text(
                    'No meaning yet',
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: Colors.orange.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
            Positioned(
              top: 0,
              right: 0,
              child: AnimatedScale(
                scale: isSelectionMode ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: AnimatedOpacity(
                  opacity: isSelectionMode ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 150),
                  child: Icon(
                    isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: isSelected ? Colors.blue : Colors.grey.shade400,
                    size: 20,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --- UNKNOWN WORDS GROUP + 1-CLICK GEMINI LOOKUP SCREEN ---
class UnknownWordsScreen extends StatefulWidget {
  final VocabState state;
  const UnknownWordsScreen({super.key, required this.state});

  @override
  State<UnknownWordsScreen> createState() => _UnknownWordsScreenState();
}

class _UnknownWordsScreenState extends State<UnknownWordsScreen> {
  final Set<String> _selectedIds = {};
  bool _initialized = false;
  bool _showPromptPreview = false;

  void _syncSelections(List<VocabNote> unknown) {
    final validIds = unknown.map((e) => e.id).toSet();
    if (!_initialized) {
      _selectedIds.addAll(validIds);
      _initialized = true;
    } else {
      _selectedIds.retainAll(validIds);
    }
  }

  List<String> _selectedWords(List<VocabNote> unknown) {
    return unknown
        .where((n) => _selectedIds.contains(n.id))
        .map((n) => n.word)
        .toList();
  }

  Future<void> _launchGemini(List<String> words, {bool preferBrowser = false}) async {
    if (words.isEmpty) return;
    final prompt = VocabState.buildGeminiPrompt(words);
    final status = await GeminiLauncher.openGeminiWithPrompt(
      prompt,
      preferBrowser: preferBrowser,
    );

    if (!mounted) return;
    final String feedback;
    switch (status) {
      case GeminiLaunchStatus.geminiApp:
        feedback = 'Prompt ready & copied! Tap Send in Gemini.';
        break;
      case GeminiLaunchStatus.browser:
        feedback = 'Opening Gemini & copied prompt (${words.length} word${words.length > 1 ? 's' : ''}).';
        break;
      case GeminiLaunchStatus.clipboardOnly:
        feedback = 'Prompt copied! Paste into Gemini and press Enter.';
        break;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(feedback), backgroundColor: Colors.green),
    );
  }

  Future<void> _pasteGeminiReply() async {
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboardData?.text?.trim() ?? '';
    if (!mounted) return;

    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Clipboard is empty. Copy Gemini\'s word - meaning block first!'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final result = await widget.state.importLibrary(
      text,
      replaceAll: false,
      updateEmptyMeanings: true,
    );
    if (!mounted) return;

    final changed = result.addedCount + result.updatedCount;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: !result.success
            ? Colors.red
            : (changed > 0 ? Colors.green : Colors.orange),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final unknown = widget.state.unknownWords;
        _syncSelections(unknown);
        final selectedWords = _selectedWords(unknown);
        final isDark = widget.state.isDarkMode;
        final promptPreview = selectedWords.isEmpty
            ? ''
            : VocabState.buildGeminiPrompt(selectedWords);

        return Scaffold(
          appBar: AppBar(
            title: Text('Unknown Words (${unknown.length})'),
            actions: [
              if (unknown.isNotEmpty)
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_selectedIds.length == unknown.length) {
                        _selectedIds.clear();
                      } else {
                        _selectedIds
                          ..clear()
                          ..addAll(unknown.map((e) => e.id));
                      }
                    });
                  },
                  child: Text(
                    _selectedIds.length == unknown.length ? 'Deselect' : 'Select All',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          body: unknown.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle_outline, size: 64, color: Colors.green.shade400),
                        const SizedBox(height: 16),
                        const Text(
                          'All words already have meanings!',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Save new words without meanings and they will appear grouped here automatically.',
                          style: TextStyle(color: Colors.grey),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.grey.shade900 : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.auto_awesome, color: Colors.orange.shade600, size: 20),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text(
                                    '1-Click Gemini Lookup',
                                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => setState(() => _showPromptPreview = !_showPromptPreview),
                                  child: Text(_showPromptPreview ? 'Hide Prompt' : 'Preview Prompt'),
                                ),
                              ],
                            ),
                            Text(
                              'Groups all words with empty meanings and sends a strict word - meaning prompt so you can copy Gemini\'s block straight back here.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: isDark ? Colors.grey.shade400 : Colors.black54,
                              ),
                            ),
                            AnimatedSize(
                              duration: const Duration(milliseconds: 220),
                              curve: Curves.easeOutCubic,
                              child: _showPromptPreview && promptPreview.isNotEmpty
                                  ? Container(
                                      margin: const EdgeInsets.only(top: 10),
                                      padding: const EdgeInsets.all(10),
                                      constraints: const BoxConstraints(maxHeight: 160),
                                      decoration: BoxDecoration(
                                        color: isDark ? Colors.black : Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: SingleChildScrollView(
                                        child: SelectableText(
                                          promptPreview,
                                          style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        addAutomaticKeepAlives: false,
                        itemCount: unknown.length,
                        itemBuilder: (context, index) {
                          final note = unknown[index];
                          final isSelected = _selectedIds.contains(note.id);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? Colors.orange.withValues(alpha: isDark ? 0.15 : 0.08)
                                    : Theme.of(context).cardColor,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? Colors.orange
                                      : (isDark ? Colors.grey.shade800 : Colors.grey.shade300),
                                ),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(14),
                                clipBehavior: Clip.antiAlias,
                                child: CheckboxListTile(
                                  value: isSelected,
                                  activeColor: Colors.orange,
                                  title: Text(
                                    note.word,
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                                  ),
                                  subtitle: const Text('Empty meaning', style: TextStyle(fontSize: 12, color: Colors.grey)),
                                  secondary: IconButton(
                                    icon: const Icon(Icons.edit_outlined, size: 20),
                                    tooltip: 'Edit manually',
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        buildSeamlessRoute(AddNoteScreen(state: widget.state, existingNote: note)),
                                      );
                                    },
                                  ),
                                  onChanged: (val) {
                                    setState(() {
                                      if (val == true) {
                                        _selectedIds.add(note.id);
                                      } else {
                                        _selectedIds.remove(note.id);
                                      }
                                    });
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
          bottomNavigationBar: unknown.isEmpty
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isDark ? Colors.white : Colors.black,
                                  foregroundColor: isDark ? Colors.black : Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 15),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                ),
                                onPressed: selectedWords.isEmpty
                                    ? null
                                    : () => _launchGemini(selectedWords),
                                icon: const Icon(Icons.auto_awesome),
                                label: Text(
                                  'Open Gemini (${selectedWords.length})',
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filledTonal(
                              tooltip: 'Open Gemini in Browser',
                              onPressed: selectedWords.isEmpty
                                  ? null
                                  : () => _launchGemini(selectedWords, preferBrowser: true),
                              icon: const Icon(Icons.open_in_browser),
                            ),
                            IconButton.filledTonal(
                              tooltip: 'Copy Prompt Only',
                              onPressed: selectedWords.isEmpty
                                  ? null
                                  : () async {
                                      await Clipboard.setData(ClipboardData(text: promptPreview));
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Prompt copied!'), backgroundColor: Colors.green),
                                      );
                                    },
                              icon: const Icon(Icons.copy),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            onPressed: _pasteGeminiReply,
                            icon: const Icon(Icons.paste),
                            label: const Text(
                              'Paste Gemini Reply (Fill Meanings)',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}

// --- IMPROVED IMPORT & EXPORT LIBRARY SCREEN ---
class ImportExportScreen extends StatefulWidget {
  final VocabState state;
  final int initialTab;
  const ImportExportScreen({super.key, required this.state, this.initialTab = 0});

  @override
  State<ImportExportScreen> createState() => _ImportExportScreenState();
}

class _ImportExportScreenState extends State<ImportExportScreen> {
  final TextEditingController _importCtrl = TextEditingController();
  ExportScope _exportScope = ExportScope.all;
  bool _exportAsJson = true;
  bool _replaceAll = false;
  QRImportResult? _previewResult;

  @override
  void initState() {
    super.initState();
    _importCtrl.addListener(_updatePreview);
  }

  @override
  void dispose() {
    _importCtrl.removeListener(_updatePreview);
    _importCtrl.dispose();
    super.dispose();
  }

  void _updatePreview() {
    final text = _importCtrl.text.trim();
    setState(() {
      _previewResult = text.isEmpty
          ? null
          : widget.state.previewImport(text, replaceAll: _replaceAll, updateEmptyMeanings: true);
    });
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (!mounted) return;
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard is empty.')),
      );
      return;
    }
    _importCtrl.text = text;
  }

  Future<void> _runImport() async {
    final raw = _importCtrl.text.trim();
    if (raw.isEmpty) return;

    if (_replaceAll) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace Entire Library?'),
          content: const Text('This will overwrite all existing words with the imported list.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Replace', style: TextStyle(color: Colors.red)),
            ),
          ],
        ),
      );
      if (confirm != true || !mounted) return;
    }

    final result = await widget.state.importLibrary(
      raw,
      replaceAll: _replaceAll,
      updateEmptyMeanings: true,
    );
    if (!mounted) return;

    final changed = result.addedCount + result.updatedCount;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: !result.success
            ? Colors.red
            : (changed > 0 ? Colors.green : Colors.orange),
      ),
    );
    if (result.success && changed > 0) {
      _importCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.state.isDarkMode;
    final primaryBtnColor = isDark ? Colors.white : Colors.black;
    final onPrimaryBtnColor = isDark ? Colors.black : Colors.white;

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab.clamp(0, 1),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Import / Export'),
          bottom: TabBar(
            indicatorColor: isDark ? Colors.white : Colors.black,
            labelColor: isDark ? Colors.white : Colors.black,
            unselectedLabelColor: Colors.grey,
            tabs: const [Tab(text: 'Export'), Tab(text: 'Import')],
          ),
        ),
        body: ListenableBuilder(
          listenable: widget.state,
          builder: (context, _) {
            final scopedNotes = widget.state.notesForScope(_exportScope);
            final exportedPayload = widget.state.exportFormatted(
              asJson: _exportAsJson,
              prettyJson: true,
              scope: _exportScope,
            );
            final qrPayload = widget.state.exportFormatted(
              asJson: true,
              prettyJson: false,
              scope: _exportScope,
            );

            return TabBarView(
              children: [
                // --- EXPORT TAB ---
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('Scope', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text('All (${widget.state.notes.length})'),
                            selected: _exportScope == ExportScope.all,
                            onSelected: (_) => setState(() => _exportScope = ExportScope.all),
                          ),
                          ChoiceChip(
                            label: Text('No Meaning (${widget.state.unknownWords.length})'),
                            selected: _exportScope == ExportScope.unknownOnly,
                            onSelected: (_) => setState(() => _exportScope = ExportScope.unknownOnly),
                          ),
                          ChoiceChip(
                            label: Text('To Study (${widget.state.notesForScope(ExportScope.toStudy).length})'),
                            selected: _exportScope == ExportScope.toStudy,
                            onSelected: (_) => setState(() => _exportScope = ExportScope.toStudy),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text('Format', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment<bool>(value: true, label: Text('JSON Backup'), icon: Icon(Icons.data_object)),
                          ButtonSegment<bool>(value: false, label: Text('Word - Meaning'), icon: Icon(Icons.notes)),
                        ],
                        selected: {_exportAsJson},
                        onSelectionChanged: (s) => setState(() => _exportAsJson = s.first),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey.shade900 : Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade300),
                          ),
                          child: scopedNotes.isEmpty
                              ? const Center(child: Text('No words in selected scope.', style: TextStyle(color: Colors.grey)))
                              : SingleChildScrollView(
                                  child: SelectableText(
                                    exportedPayload,
                                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5),
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primaryBtnColor,
                                foregroundColor: onPrimaryBtnColor,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                              ),
                              onPressed: scopedNotes.isEmpty
                                  ? null
                                  : () async {
                                      await Clipboard.setData(ClipboardData(text: exportedPayload));
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Copied ${scopedNotes.length} word(s)!'),
                                          backgroundColor: Colors.green,
                                        ),
                                      );
                                    },
                              icon: const Icon(Icons.copy),
                              label: const Text('Copy', style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filledTonal(
                            tooltip: 'Share',
                            onPressed: scopedNotes.isEmpty
                                ? null
                                : () async {
                                    final shared = await GeminiLauncher.shareText(exportedPayload);
                                    if (!shared && context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('Copied to clipboard to share!'), backgroundColor: Colors.green),
                                      );
                                    }
                                  },
                            icon: const Icon(Icons.share),
                          ),
                          IconButton.filledTonal(
                            tooltip: 'Show as QR',
                            onPressed: scopedNotes.isEmpty
                                ? null
                                : () {
                                    Navigator.push(
                                      context,
                                      buildSeamlessRoute(QRExportScreen(payload: qrPayload)),
                                    );
                                  },
                            icon: const Icon(Icons.qr_code_2),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // --- IMPORT TAB ---
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.paste, size: 18),
                            label: const Text('Paste Clipboard'),
                            onPressed: _pasteFromClipboard,
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.qr_code_scanner, size: 18),
                            label: const Text('Scan QR'),
                            onPressed: () async {
                              final String? result = await Navigator.push(
                                context,
                                buildSeamlessRoute(const QRScannerScreen()),
                              );
                              if (result != null && context.mounted) {
                                final importResult = await widget.state.importQrData(result);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(importResult.message),
                                    backgroundColor: !importResult.success
                                        ? Colors.red
                                        : (importResult.addedCount > 0 ? Colors.green : Colors.orange),
                                  ),
                                );
                              }
                            },
                          ),
                          if (_importCtrl.text.isNotEmpty)
                            ActionChip(
                              avatar: const Icon(Icons.clear, size: 18),
                              label: const Text('Clear'),
                              onPressed: () => _importCtrl.clear(),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Replace entire library', style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          _replaceAll
                              ? 'Overwrites current library with deduplicated import'
                              : 'Smart Merge: adds new words, fills empty meanings, rejects duplicates',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: _replaceAll,
                        onChanged: (val) {
                          setState(() => _replaceAll = val);
                          _updatePreview();
                        },
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: TextField(
                          controller: _importCtrl,
                          maxLines: null,
                          expands: true,
                          textAlignVertical: TextAlignVertical.top,
                          decoration: InputDecoration(
                            hintText: 'Paste JSON backup OR "word - meaning" lines (including Gemini output)...',
                            filled: true,
                            fillColor: isDark ? Colors.grey.shade900 : Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: isDark ? Colors.grey.shade800 : Colors.grey.shade300),
                            ),
                          ),
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ),
                      if (_previewResult != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: (!_previewResult!.success
                                    ? Colors.red
                                    : (_previewResult!.addedCount + _previewResult!.updatedCount > 0
                                        ? Colors.green
                                        : Colors.orange))
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            _previewResult!.message,
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryBtnColor,
                          foregroundColor: onPrimaryBtnColor,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                        ),
                        onPressed: (_previewResult != null &&
                                _previewResult!.success &&
                                (_previewResult!.addedCount + _previewResult!.updatedCount > 0))
                            ? _runImport
                            : null,
                        icon: const Icon(Icons.download_done),
                        label: Text(
                          _replaceAll ? 'Replace Library' : 'Import & Merge',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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
    );
  }
}

// --- ADD / EDIT / BATCH INPUT SCREEN ---
class AddNoteScreen extends StatefulWidget {
  final VocabState state;
  final VocabNote? existingNote;

  const AddNoteScreen({super.key, required this.state, this.existingNote});

  @override
  State<AddNoteScreen> createState() => _AddNoteScreenState();
}

class _AddNoteScreenState extends State<AddNoteScreen> {
  final wordCtrl = TextEditingController();
  final meaningCtrl = TextEditingController();
  final batchCtrl = TextEditingController();
  bool _isKnown = false;

  @override
  void initState() {
    super.initState();
    if (widget.existingNote != null) {
      wordCtrl.text = widget.existingNote!.word;
      meaningCtrl.text = widget.existingNote!.meaning;
      _isKnown = widget.existingNote!.isKnown;
    }
  }

  @override
  void dispose() {
    wordCtrl.dispose();
    meaningCtrl.dispose();
    batchCtrl.dispose();
    super.dispose();
  }

  void _save(bool isBatch) {
    if (isBatch) {
      if (batchCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Paste some words first!')),
        );
        return;
      }
      final result = widget.state.addBatch(batchCtrl.text);
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: (result.addedCount + result.updatedCount > 0) ? Colors.green : Colors.orange,
        ),
      );
      return;
    } else {
      if (wordCtrl.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter a word.')),
        );
        return;
      }
      if (widget.existingNote != null) {
        widget.state.updateNote(widget.existingNote!.id, wordCtrl.text, meaningCtrl.text, isKnown: _isKnown);
      } else {
        widget.state.addSingle(wordCtrl.text, meaningCtrl.text, isKnown: _isKnown);
      }
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existingNote != null;
    final isDark = widget.state.isDarkMode;
    final primaryBtnColor = isDark ? Colors.white : Colors.black;
    final onPrimaryBtnColor = isDark ? Colors.black : Colors.white;

    return DefaultTabController(
      length: isEditing ? 1 : 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(isEditing ? 'Edit Note' : 'New Note'),
          actions: [
            if (isEditing) ...[
              IconButton(
                icon: const Icon(Icons.qr_code, color: Colors.blue),
                tooltip: 'Show QR Code',
                onPressed: () {
                  final jsonString = json.encode([widget.existingNote!.toJson()]);
                  Navigator.push(
                    context,
                    buildSeamlessRoute(QRExportScreen(payload: jsonString)),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () {
                  widget.state.deleteNote(widget.existingNote!.id);
                  Navigator.pop(context);
                },
              ),
            ]
          ],
          bottom: isEditing
              ? null
              : TabBar(
                  indicatorColor: isDark ? Colors.white : Colors.black,
                  labelColor: isDark ? Colors.white : Colors.black,
                  unselectedLabelColor: Colors.grey,
                  tabs: const [Tab(text: 'Single Word'), Tab(text: 'Smart Batch Paste')],
                ),
        ),
        body: TabBarView(
          children: [
            Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                children: [
                  TextField(
                    controller: wordCtrl,
                    autofocus: !isEditing,
                    style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w900),
                    decoration: const InputDecoration(hintText: 'Word', border: InputBorder.none),
                  ),
                  const Divider(),
                  Expanded(
                    child: TextField(
                      controller: meaningCtrl,
                      maxLines: null,
                      style: const TextStyle(fontSize: 18),
                      decoration: const InputDecoration(hintText: 'Type your meaning or notes here...', border: InputBorder.none),
                    ),
                  ),
                  CheckboxListTile(
                    value: _isKnown,
                    onChanged: (value) => setState(() => _isKnown = value ?? false),
                    title: const Text('Known word'),
                    subtitle: const Text('Hide it from multiple-choice quizzes.'),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryBtnColor,
                        foregroundColor: onPrimaryBtnColor,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      onPressed: () => _save(false),
                      child: const Text('Save Note', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                  )
                ],
              ),
            ),
            if (!isEditing)
              Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.grey.shade900 : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        "Paste words (including Gemini's 'word - meaning' reply). Existing words with empty meanings will be updated automatically without duplicates!",
                        style: TextStyle(color: isDark ? Colors.white70 : Colors.black87),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: TextField(
                        controller: batchCtrl,
                        maxLines: null,
                        style: const TextStyle(fontSize: 16),
                        decoration: const InputDecoration(
                          hintText: 'Paste words here...\n\ndog: a loyal animal\ncat - a sneaky pet\nbird = flies around',
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primaryBtnColor,
                          foregroundColor: onPrimaryBtnColor,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        onPressed: () => _save(true),
                        child: const Text('Process & Save All', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                      ),
                    )
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// --- QR EXPORT (ANIMATED FLIPBOOK) ---
class QRExportScreen extends StatefulWidget {
  final String payload;
  const QRExportScreen({super.key, required this.payload});

  @override
  State<QRExportScreen> createState() => _QRExportScreenState();
}

class _QRExportScreenState extends State<QRExportScreen> {
  // Keep chunks under 600 chars so UTF-8 multi-byte text stays safely within QR capacity
  final int chunkSize = 600;
  List<String> chunks = [];
  Timer? timer;
  int currentIndex = 0;

  @override
  void initState() {
    super.initState();
    final String jsonStr = widget.payload;

    if (jsonStr.isEmpty) {
      chunks = const [];
      return;
    }

    if (jsonStr.length <= chunkSize) {
      chunks.add(jsonStr);
    } else {
      final int total = (jsonStr.length / chunkSize).ceil();
      for (int i = 0; i < total; i++) {
        final int start = i * chunkSize;
        final int end = (start + chunkSize < jsonStr.length) ? start + chunkSize : jsonStr.length;
        chunks.add("VQR|${i + 1}|$total|${jsonStr.substring(start, end)}");
      }
    }

    if (chunks.length > 1) {
      timer = Timer.periodic(const Duration(milliseconds: 1000), (t) {
        if (mounted) {
          setState(() {
            currentIndex = (currentIndex + 1) % chunks.length;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    chunks.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (chunks.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Scan Me')),
        body: const Center(child: Text('Nothing to export as QR.')),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Scan Me')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              color: Colors.white,
              child: QrImageView(
                data: chunks[currentIndex],
                version: QrVersions.auto,
                errorCorrectionLevel: QrErrorCorrectLevel.L,
                size: 300.0,
              ),
            ),
            const SizedBox(height: 32),
            if (chunks.length > 1) ...[
              Text(
                'Data is massive. Flashing sequence...',
                style: TextStyle(color: Colors.grey.shade500, fontSize: 14),
              ),
              const SizedBox(height: 8),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Text(
                  'Part ${currentIndex + 1} of ${chunks.length}',
                  key: ValueKey(currentIndex),
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
              ),
            ] else
              const Text('Scan this code to import data', style: TextStyle(fontSize: 16)),
          ],
        ),
      ),
    );
  }
}

// --- QR SCANNER ---
class QRScannerScreen extends StatefulWidget {
  const QRScannerScreen({super.key});

  @override
  State<QRScannerScreen> createState() => _QRScannerScreenState();
}

class _QRScannerScreenState extends State<QRScannerScreen> {
  final MobileScannerController _scannerController = MobileScannerController();
  bool _isDone = false;
  Set<int> scannedIndices = {};
  int totalExpected = 1;
  List<String> payloadChunks = [];

  @override
  void dispose() {
    _scannerController.dispose();
    super.dispose();
  }

  void _completeScan(String result) {
    if (_isDone) return;
    _isDone = true;
    _scannerController.stop();
    if (mounted) {
      Navigator.pop(context, result);
    }
  }

  void _handleScannedCode(String code) {
    if (_isDone) return;

    if (code.startsWith("VQR|")) {
      final parts = code.split('|');
      if (parts.length >= 4) {
        final int? index = int.tryParse(parts[1]);
        final int? total = int.tryParse(parts[2]);
        if (index == null || total == null || total <= 0 || index < 1 || index > total) {
          return;
        }
        final String payload = parts.sublist(3).join('|');

        // Reset buffer if starting fresh or switching to a different QR sequence
        if (payloadChunks.isEmpty || total != totalExpected) {
          payloadChunks = List.filled(total, "");
          scannedIndices.clear();
          totalExpected = total;
        }

        if (!scannedIndices.contains(index)) {
          setState(() {
            payloadChunks[index - 1] = payload;
            scannedIndices.add(index);
          });

          if (scannedIndices.length == totalExpected) {
            final joined = payloadChunks.join("");
            payloadChunks = [];
            _completeScan(joined);
          }
        }
      }
    } else {
      _completeScan(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scanner')),
      body: Stack(
        children: [
          MobileScanner(
            controller: _scannerController,
            onDetect: (capture) {
              for (final barcode in capture.barcodes) {
                if (_isDone) break;
                final raw = barcode.rawValue;
                if (raw != null) {
                  _handleScannedCode(raw);
                }
              }
            },
          ),
          if (totalExpected > 1)
            Positioned(
              bottom: 40,
              left: 20,
              right: 20,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Collecting pieces: ${scannedIndices.length} / $totalExpected',
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Keep the camera pointed at the flashing QR codes until complete.',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
        ],
      ),
    );
  }
}

// --- MULTIPLE CHOICE QUIZ SCREEN ---
class MultipleChoiceQuizScreen extends StatefulWidget {
  final VocabState state;
  const MultipleChoiceQuizScreen({super.key, required this.state});

  @override
  State<MultipleChoiceQuizScreen> createState() => _MultipleChoiceQuizScreenState();
}

class _MultipleChoiceQuizScreenState extends State<MultipleChoiceQuizScreen> {
  final math.Random _rng = math.Random();
  late List<VocabNote> _quizWords;
  late List<String> _distractorPool;
  int _currentIndex = 0;
  int _score = 0;
  late List<String> _currentOptions;
  bool _answered = false;
  String _selectedAnswer = '';
  Timer? _nextQuestionTimer;

  @override
  void initState() {
    super.initState();
    _setupQuiz();
  }

  @override
  void dispose() {
    _nextQuestionTimer?.cancel();
    super.dispose();
  }

  void _setupQuiz() {
    _quizWords = widget.state.notes
        .where((note) => !note.isKnown && note.hasMeaning)
        .toList()
      ..shuffle(_rng);
    if (_quizWords.length < 4) {
      _quizWords = [];
      _distractorPool = const [];
      return;
    }

    _distractorPool = _quizWords
        .map((n) => n.meaning.trim())
        .where((m) => m.isNotEmpty)
        .toSet()
        .toList();
    _generateOptions();
  }

  void _generateOptions() {
    if (_quizWords.isEmpty) return;

    final VocabNote currentWord = _quizWords[_currentIndex];
    final Set<String> optionsSet = {currentWord.meaning};

    if (_distractorPool.length > 1) {
      int attempts = 0;
      while (optionsSet.length < 4 && attempts < _distractorPool.length * 3) {
        optionsSet.add(_distractorPool[_rng.nextInt(_distractorPool.length)]);
        attempts++;
      }
      if (optionsSet.length < 4) {
        for (final candidate in _distractorPool) {
          if (optionsSet.length >= 4) break;
          optionsSet.add(candidate);
        }
      }
    }

    int fallback = 1;
    while (optionsSet.length < 4) {
      optionsSet.add("Unknown meaning $fallback");
      fallback++;
    }

    _currentOptions = optionsSet.toList()..shuffle(_rng);
    _answered = false;
    _selectedAnswer = '';
  }

  void _submitAnswer(String answer) {
    if (_answered) return;

    setState(() {
      _answered = true;
      _selectedAnswer = answer;
      if (answer == _quizWords[_currentIndex].meaning) {
        _score++;
      }
    });

    _nextQuestionTimer?.cancel();
    _nextQuestionTimer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      if (_currentIndex < _quizWords.length - 1) {
        setState(() {
          _currentIndex++;
          _generateOptions();
        });
      } else {
        _showResults();
      }
    });
  }

  void _showResults() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        title: const Text("Quiz Complete!"),
        content: Text("You scored $_score out of ${_quizWords.length}."),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              if (mounted) Navigator.pop(context);
            },
            child: const Text("Done"),
          )
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_quizWords.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Multiple Choice Quiz')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Not enough unmarked words with meanings to quiz.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18),
            ),
          ),
        ),
      );
    }

    final VocabNote currentWord = _quizWords[_currentIndex];
    final isDark = widget.state.isDarkMode;

    return Scaffold(
      appBar: AppBar(
        title: Text('${_currentIndex + 1} / ${_quizWords.length}'),
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.05, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: Padding(
          key: ValueKey(_currentIndex),
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(flex: 1),
              Text(
                currentWord.word,
                style: const TextStyle(fontSize: 48, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                'Select the correct meaning',
                style: TextStyle(fontSize: 16, color: isDark ? Colors.grey.shade400 : Colors.grey.shade700),
                textAlign: TextAlign.center,
              ),
              const Spacer(flex: 2),
              ..._currentOptions.map((option) {
                Color buttonColor = Theme.of(context).cardColor;
                Color textColor = Theme.of(context).textTheme.bodyLarge?.color ?? Colors.black;

                if (_answered) {
                  if (option == currentWord.meaning) {
                    buttonColor = isDark ? Colors.green.shade800 : Colors.green.shade200;
                    textColor = isDark ? Colors.white : Colors.black;
                  } else if (option == _selectedAnswer) {
                    buttonColor = isDark ? Colors.red.shade900 : Colors.red.shade200;
                    textColor = isDark ? Colors.white : Colors.black;
                  }
                }

                return Padding(
                  padding: const EdgeInsets.only(bottom: 12.0),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _submitAnswer(option),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: buttonColor,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.04),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Text(
                          option,
                          style: TextStyle(fontSize: 16, color: textColor, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                );
              }),
              const Spacer(flex: 1),
            ],
          ),
        ),
      ),
    );
  }
}

// --- FLASHCARD REVIEW SCREEN ---
class FlashcardScreen extends StatefulWidget {
  final VocabState state;
  const FlashcardScreen({super.key, required this.state});

  @override
  State<FlashcardScreen> createState() => _FlashcardScreenState();
}

class _FlashcardScreenState extends State<FlashcardScreen> {
  late List<VocabNote> practiceNotes;
  int currentIndex = 0;

  @override
  void initState() {
    super.initState();
    practiceNotes = List.from(widget.state.notes)..shuffle();
  }

  void _nextCard() {
    if (currentIndex < practiceNotes.length - 1) {
      setState(() => currentIndex++);
    } else {
      Navigator.pop(context);
    }
  }

  void _prevCard() {
    if (currentIndex > 0) {
      setState(() => currentIndex--);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (practiceNotes.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Flashcards')),
        body: const Center(child: Text('No words available to review.')),
      );
    }

    final note = practiceNotes[currentIndex];
    final isDark = widget.state.isDarkMode;

    return Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.grey.shade200,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('${currentIndex + 1} / ${practiceNotes.length}'),
      ),
      body: Center(
        child: GestureDetector(
          onHorizontalDragEnd: (details) {
            final velocity = details.primaryVelocity ?? 0;
            if (velocity < -200) {
              _nextCard();
            } else if (velocity > 200) {
              _prevCard();
            }
          },
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (Widget child, Animation<double> animation) {
              return FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.08, 0),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              );
            },
            child: _FlippableFlashcard(
              key: ValueKey('${currentIndex}_${note.id}'),
              note: note,
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? Colors.white : Colors.black,
              foregroundColor: isDark ? Colors.black : Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
            ),
            onPressed: _nextCard,
            child: Text(
              currentIndex == practiceNotes.length - 1 ? 'Finish Practice' : 'Next Word',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ),
    );
  }
}

class _FlippableFlashcard extends StatefulWidget {
  final VocabNote note;
  const _FlippableFlashcard({super.key, required this.note});

  @override
  State<_FlippableFlashcard> createState() => _FlippableFlashcardState();
}

class _FlippableFlashcardState extends State<_FlippableFlashcard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flipController;
  late final Animation<double> _flipAnimation;
  bool _isFlipped = false;

  @override
  void initState() {
    super.initState();
    _flipController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _flipAnimation = CurvedAnimation(
      parent: _flipController,
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _flipController.dispose();
    super.dispose();
  }

  void _toggleFlip() {
    if (_isFlipped) {
      _flipController.reverse();
    } else {
      _flipController.forward();
    }
    _isFlipped = !_isFlipped;
  }

  @override
  Widget build(BuildContext context) {
    final hasMeaning = widget.note.hasMeaning;

    return GestureDetector(
      onTap: _toggleFlip,
      child: AnimatedBuilder(
        animation: _flipAnimation,
        builder: (context, _) {
          final angle = _flipAnimation.value * math.pi;
          final showBack = angle > (math.pi / 2);
          final displayAngle = showBack ? angle - math.pi : angle;
          final text = showBack
              ? (hasMeaning ? widget.note.meaning : 'No meaning yet')
              : widget.note.word;

          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.001)
              ..rotateY(displayAngle),
            child: Container(
              width: MediaQuery.of(context).size.width * 0.85,
              height: MediaQuery.of(context).size.height * 0.5,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 12)],
              ),
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: showBack ? 24 : 40,
                        fontWeight: showBack ? FontWeight.normal : FontWeight.w900,
                        fontStyle: (showBack && !hasMeaning) ? FontStyle.italic : FontStyle.normal,
                        color: (showBack && !hasMeaning) ? Colors.grey : null,
                      ),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      showBack ? 'Tap to see word' : 'Tap to reveal meaning',
                      style: const TextStyle(color: Colors.grey, fontSize: 14),
                    )
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
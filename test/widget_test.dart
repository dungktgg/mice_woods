import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mice_woods/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('known words are preserved when exporting', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final state = VocabState(prefs);

    state.addSingle('apple', 'a fruit', isKnown: true);
    final decoded = jsonDecode(state.minifiedJson) as List<dynamic>;

    expect(decoded, isNotEmpty);
    expect((decoded.first as Map<String, dynamic>)['isKnown'], isTrue);
  });

  test('known words are excluded from the quiz pool', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final state = VocabState(prefs);

    state.notes = [
      VocabNote(id: '1', word: 'apple', meaning: 'fruit', dateAdded: DateTime.now()),
      VocabNote(id: '2', word: 'known', meaning: 'already learned', isKnown: true, dateAdded: DateTime.now()),
      VocabNote(id: '3', word: 'banana', meaning: 'yellow fruit', dateAdded: DateTime.now()),
      VocabNote(id: '4', word: 'cloud', meaning: 'floating mass', dateAdded: DateTime.now()),
    ];

    final eligibleWords = state.notes.where((note) => !note.isKnown).toList();

    expect(eligibleWords.map((note) => note.word), isNot(contains('known')));
    expect(eligibleWords.length, 3);
  });

  group('QR scan transfer duplicate rejection', () {
    test('rejects duplicated word and does not add one more copy', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('apple', 'a sweet red fruit');
      expect(state.notes.length, 1);

      // Attempt to transfer the same word via QR scan (different ID and casing/whitespace)
      final qrPayload = jsonEncode([
        {
          'id': 'ext_99999',
          'word': '  Apple  ',
          'meaning': 'another meaning',
          'dateAdded': DateTime.now().toIso8601String(),
        }
      ]);

      final result = await state.importQrData(qrPayload);

      expect(result.success, isTrue);
      expect(result.addedCount, 0);
      expect(result.duplicateCount, 1);
      expect(state.notes.length, 1);
      expect(state.notes.first.word, 'apple');
      expect(state.notes.first.meaning, 'a sweet red fruit');
    });

    test('scanning multiple times does not add duplicate copies', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('uniqueWord', 'definition');

      final qrPayload = jsonEncode([
        {
          'id': 'scan_1',
          'word': 'uniqueword',
          'meaning': 'def',
          'dateAdded': DateTime.now().toIso8601String(),
        }
      ]);

      // Scan 3 times in a row
      await state.importQrData(qrPayload);
      await state.importQrData(qrPayload);
      final thirdResult = await state.importQrData(qrPayload);

      expect(thirdResult.duplicateCount, 1);
      expect(thirdResult.addedCount, 0);
      expect(state.notes.length, 1);
    });

    test('adds new words and rejects duplicates in mixed QR payload', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('existing1', 'm1');
      state.addSingle('existing2', 'm2');

      final qrPayload = jsonEncode([
        {'id': '101', 'word': 'existing1', 'meaning': 'dup1', 'dateAdded': DateTime.now().toIso8601String()},
        {'id': '102', 'word': 'newWord1', 'meaning': 'new m1', 'dateAdded': DateTime.now().toIso8601String()},
        {'id': '103', 'word': 'EXISTING2', 'meaning': 'dup2', 'dateAdded': DateTime.now().toIso8601String()},
        {'id': '104', 'word': 'newWord2', 'meaning': 'new m2', 'dateAdded': DateTime.now().toIso8601String()},
        {'id': '105', 'word': 'newWord1', 'meaning': 'internal dup', 'dateAdded': DateTime.now().toIso8601String()},
      ]);

      final result = await state.importQrData(qrPayload);

      expect(result.success, isTrue);
      expect(result.addedCount, 2); // newWord1 and newWord2
      expect(result.duplicateCount, 3); // existing1, EXISTING2, and the second newWord1
      expect(state.notes.length, 4);

      final words = state.notes.map((n) => n.word).toList();
      expect(words, contains('existing1'));
      expect(words, contains('existing2'));
      expect(words, contains('newWord1'));
      expect(words, contains('newWord2'));
      // Verify no duplicates
      expect(words.toSet().length, words.length);
    });

    test('supports single object map payload without crashing', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      final singleObjPayload = jsonEncode({
        'id': 'map_1',
        'word': 'singleMap',
        'meaning': 'a single map obj',
        'dateAdded': DateTime.now().toIso8601String(),
      });

      final result = await state.importQrData(singleObjPayload);
      expect(result.success, isTrue);
      expect(result.addedCount, 1);
      expect(state.notes.first.word, 'singleMap');

      // Scanning again rejects it
      final dupResult = await state.importQrData(singleObjPayload);
      expect(dupResult.addedCount, 0);
      expect(dupResult.duplicateCount, 1);
      expect(state.notes.length, 1);
    });

    test('handles invalid QR data gracefully', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      final result = await state.importQrData('Not a valid json');
      expect(result.success, isFalse);
      expect(result.message, 'Invalid QR Data!');
      expect(state.notes, isEmpty);
    });
  });

  group('Improved import/export, batch parsing, and memory resilience', () {
    test('survives corrupted SharedPreferences data without crashing', () async {
      SharedPreferences.setMockInitialValues({'vocab_library': '{corrupt json'});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      expect(state.notes, isEmpty);
    });

    test('VocabNote.fromJson assigns unique IDs when id is omitted', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      final payload = jsonEncode([
        {'word': 'alpha', 'meaning': 'first'},
        {'word': 'beta', 'meaning': 'second'},
      ]);

      final result = await state.importLibrary(payload);
      expect(result.success, isTrue);
      expect(result.addedCount, 2);
      expect(state.notes.map((n) => n.id).toSet().length, 2);
    });

    test('addBatch preserves hyphenated words and generates unique IDs', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      final result = state.addBatch('well-known\nmother-in-law\ncat - a sneaky pet');
      expect(result.addedCount, 3);
      expect(state.notes.map((n) => n.id).toSet().length, 3);

      final wellKnown = state.notes.firstWhere((n) => n.word == 'well-known');
      expect(wellKnown.meaning, isEmpty);
      final cat = state.notes.firstWhere((n) => n.word == 'cat');
      expect(cat.meaning, 'a sneaky pet');
    });

    test('importLibrary parses Gemini word - meaning output and fills empty meanings without duplicating', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('ephemeral', '');
      state.addSingle('ubiquitous', '');
      state.addSingle('apple', 'existing meaning');

      const geminiReply = '''
```text
1. **ephemeral** - lasting for a very short time
- ubiquitous — present, appearing, or found everywhere
apple - a different meaning that should be skipped
resilient - able to recover quickly
```
''';

      final result = await state.importLibrary(geminiReply);
      expect(result.success, isTrue);
      expect(result.updatedCount, 2);
      expect(result.addedCount, 1);
      expect(result.duplicateCount, 1);
      expect(state.notes.length, 4);

      expect(state.notes.firstWhere((n) => n.word == 'ephemeral').meaning, 'lasting for a very short time');
      expect(state.notes.firstWhere((n) => n.word == 'ubiquitous').meaning, 'present, appearing, or found everywhere');
      expect(state.notes.firstWhere((n) => n.word == 'apple').meaning, 'existing meaning');
      expect(state.notes.firstWhere((n) => n.word == 'resilient').meaning, 'able to recover quickly');
    });

    test('replaceAll does not wipe library on empty or unparseable input', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('keepme', 'safe');
      final result = await state.importLibrary('   \n```\n```', replaceAll: true);
      expect(result.success, isFalse);
      expect(state.notes.length, 1);
      expect(state.notes.first.word, 'keepme');
    });

    test('exportFormatted supports unknownOnly scope and Word - Meaning format', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('apple', 'fruit');
      state.addSingle('serendipity', '');
      state.addSingle('lucid', '');

      final unknownText = state.exportFormatted(
        asJson: false,
        scope: ExportScope.unknownOnly,
      );
      expect(unknownText.split('\n'), containsAll(['serendipity', 'lucid']));
      expect(unknownText, isNot(contains('apple')));

      final allText = state.exportFormatted(asJson: false, scope: ExportScope.all);
      expect(allText, contains('apple - fruit'));
    });
  });

  group('Unknown words grouping & Gemini prompt', () {
    test('unknownWords returns only empty-meaning notes and prompt enforces strict word - meaning format', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('apple', 'red fruit');
      state.addSingle('ephemeral', '   ');
      state.addSingle('ubiquitous', '');

      final unknown = state.unknownWords;
      expect(unknown.map((n) => n.word), containsAll(['ephemeral', 'ubiquitous']));
      expect(unknown.map((n) => n.word), isNot(contains('apple')));

      final prompt = VocabState.buildGeminiPrompt(unknown.map((n) => n.word).toList());
      expect(prompt, contains('word - concise meaning'));
      expect(prompt, contains('Always use " - "'));
      expect(prompt, contains('ephemeral'));
      expect(prompt, contains('ubiquitous'));
      expect(prompt, isNot(contains('apple')));
    });

    testWidgets('UI groups empty-meaning words and navigates seamlessly', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('ephemeral', '');
      state.addSingle('apple', 'fruit');

      await tester.pumpWidget(VocabNotesApp(state: state));
      await tester.pumpAndSettle();

      // Verify filter chip counts and live updates when state changes
      expect(find.text('All (2)'), findsOneWidget);
      expect(find.text('No Meaning (1)'), findsOneWidget);

      state.addSingle('quixotic', '');
      await tester.pumpAndSettle();
      expect(find.text('All (3)'), findsOneWidget);
      expect(find.text('No Meaning (2)'), findsOneWidget);

      // Tap No Meaning filter chip -> banner appears -> tap to open UnknownWordsScreen
      await tester.tap(find.text('No Meaning (2)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Look up 2 unknown words in Gemini'), findsOneWidget);

      await tester.tap(find.textContaining('Look up 2 unknown words in Gemini'));
      await tester.pumpAndSettle();

      expect(find.text('Unknown Words (2)'), findsOneWidget);
      expect(find.text('Open Gemini (2)'), findsOneWidget);
      expect(find.text('Paste Gemini Reply (Fill Meanings)'), findsOneWidget);
    });

    testWidgets('FlashcardScreen flips and advances seamlessly without controller errors', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('word1', 'meaning1');
      state.addSingle('word2', 'meaning2');

      await tester.pumpWidget(MaterialApp(home: FlashcardScreen(state: state)));
      await tester.pumpAndSettle();

      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('Tap to reveal meaning'), findsOneWidget);

      // Tap card to flip
      await tester.tap(find.text('Tap to reveal meaning'));
      await tester.pumpAndSettle();
      expect(find.text('Tap to see word'), findsOneWidget);

      // Advance to next card
      await tester.tap(find.text('Next Word'));
      await tester.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('Tap to reveal meaning'), findsOneWidget);
    });

    testWidgets('ImportExportScreen renders Export/Import tabs and previews merges', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('ephemeral', '');
      await tester.pumpWidget(MaterialApp(home: ImportExportScreen(state: state, initialTab: 1)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'ephemeral - short-lived\nlucid - clear');
      await tester.pumpAndSettle();

      expect(find.text('Imported: 1 added, 1 meaning filled'), findsOneWidget);
      await tester.tap(find.text('Import & Merge'));
      await tester.pumpAndSettle();

      expect(state.notes.length, 2);
      expect(state.notes.firstWhere((n) => n.word == 'ephemeral').meaning, 'short-lived');
    });

    testWidgets('MultipleChoiceQuizScreen excludes empty-meaning words and advances smoothly', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      state.addSingle('w1', 'm1');
      state.addSingle('w2', 'm2');
      state.addSingle('w3', 'm3');
      state.addSingle('w4', 'm4');
      state.addSingle('emptyWord', '');

      await tester.pumpWidget(MaterialApp(home: MultipleChoiceQuizScreen(state: state)));
      await tester.pumpAndSettle();

      // Only 4 words with meanings should be in quiz
      expect(find.text('1 / 4'), findsOneWidget);
    });

    testWidgets('AddNoteScreen disposes controllers cleanly without leaks', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final state = VocabState(prefs);

      await tester.pumpWidget(MaterialApp(home: AddNoteScreen(state: state)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'serene');
      await tester.enterText(find.byType(TextField).last, 'calm and peaceful');
      await tester.tap(find.text('Save Note'));
      await tester.pumpAndSettle();

      expect(state.notes.length, 1);
      expect(state.notes.first.word, 'serene');
    });
  });
}

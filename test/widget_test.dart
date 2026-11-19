import 'dart:convert';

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
}

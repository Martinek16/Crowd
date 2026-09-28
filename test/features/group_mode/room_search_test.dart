import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/features/group_mode/room_search.dart';

void main() {
  group('foldForSearch', () {
    test('case and diacritics fall away', () {
      expect(foldForSearch('  Žabava Café '), 'zabava cafe');
    });
  });

  group('roomMatchesQuery', () {
    test('an empty query keeps everything', () {
      expect(roomMatchesQuery('Anything', ''), isTrue);
    });

    test('a substring anywhere in the name matches', () {
      expect(roomMatchesQuery('Summer Rooftop', 'roof'), isTrue);
    });

    test('one typo in a four-character query still matches', () {
      expect(roomMatchesQuery('Zabava na vrtu', 'zbava'), isTrue);
      expect(roomMatchesQuery('Rooftop', 'ruftop'), isTrue);
    });

    test('two typos need six characters', () {
      // 'rooftop' vs 'ruftop': a substitution and a deletion, six long.
      expect(typoTolerance(6), 2);
      expect(roomMatchesQuery('Rooftop', 'ruftop'), isTrue);
      // The same two mistakes in a five-character query are over budget.
      expect(typoTolerance(5), 1);
      expect(roomMatchesQuery('Rooftop', 'ruftp'), isFalse);
    });

    test('short queries are exact — otherwise the filter matches everything', () {
      expect(typoTolerance(3), 0);
      expect(roomMatchesQuery('Rooftop', 'ro'), isTrue); // substring
      expect(roomMatchesQuery('Rooftop', 'xo'), isFalse);
    });

    test('an unrelated name is not dragged in by tolerance', () {
      expect(roomMatchesQuery('Warehouse', 'zabava'), isFalse);
      expect(roomMatchesQuery('Demo Event', 'rooftop'), isFalse);
    });

    test('the query may be shorter than the word it matches', () {
      expect(roomMatchesQuery('Zabava na vrtu', 'zabav'), isTrue);
      expect(roomMatchesQuery('Zabava na vrtu', 'zabva'), isTrue);
    });

    test('a later word matches as well as the first', () {
      expect(roomMatchesQuery('Summer Rooftop Party', 'partz'), isTrue);
    });
  });
}

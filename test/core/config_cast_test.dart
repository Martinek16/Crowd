// test/core/config_cast_test.dart
//
// `dsp_version_config` is 448 numeric columns and exactly two genuine
// booleans, so Supabase hands Dart a `num` for almost every key. A cast to
// any other type yields null silently:
//
//     (cfg['bc_downbeat_anchor'] as bool?) ?? _enabled   // ALWAYS _enabled
//
// No compile error, no runtime error. The key stops existing, the Dart
// default wins forever, and the flag reads as "set" in the database while
// doing nothing on the device. bc_downbeat_anchor shipped exactly that way.
//
// Two halves: the helpers must accept every shape a column can arrive in, and
// the source must not grow a new bad cast. The second half is the point — one
// grep prevents the whole class, which is why the 359 already-correct
// `as num?` reads were left alone instead of being rewritten.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:crowd/core/dsp_params.dart';

void main() {
  group('cfgBool', () {
    test('reads the numeric wire convention (>= 0.5 is on)', () {
      expect(cfgBool({'k': 1.0}, 'k'), isTrue);
      expect(cfgBool({'k': 0.0}, 'k'), isFalse);
      expect(cfgBool({'k': 0.5}, 'k'), isTrue);
      expect(cfgBool({'k': 0.49}, 'k'), isFalse);
      expect(cfgBool({'k': 1}, 'k'), isTrue, reason: 'integer column');
    });

    test('reads a genuine boolean column', () {
      expect(cfgBool({'k': true}, 'k'), isTrue);
      expect(cfgBool({'k': false}, 'k'), isFalse);
    });

    test('reads the string forms Postgres can return for numeric', () {
      expect(cfgBool({'k': '1'}, 'k'), isTrue);
      expect(cfgBool({'k': '0'}, 'k'), isFalse);
      expect(cfgBool({'k': 'true'}, 'k'), isTrue);
      expect(cfgBool({'k': 'FALSE'}, 'k'), isFalse);
    });

    test('absent and unusable values are null, never a silent false', () {
      // Null must be distinguishable from "off", or every caller's `?? default`
      // turns an unreadable value into a deliberate-looking one.
      expect(cfgBool({}, 'k'), isNull);
      expect(cfgBool({'k': null}, 'k'), isNull);
      expect(cfgBool({'k': 'yes please'}, 'k'), isNull);
    });
  });

  group('cfgDouble / cfgInt', () {
    test('accept num, bool and string', () {
      expect(cfgDouble({'k': 2.5}, 'k'), 2.5);
      expect(cfgDouble({'k': 3}, 'k'), 3.0);
      expect(cfgDouble({'k': true}, 'k'), 1.0);
      expect(cfgDouble({'k': '4.25'}, 'k'), 4.25);
      expect(cfgDouble({}, 'k'), isNull);
    });

    test('cfgInt rounds rather than truncates', () {
      expect(cfgInt({'k': 4.6}, 'k'), 5);
      expect(cfgInt({'k': 4.4}, 'k'), 4);
      expect(cfgInt({}, 'k'), isNull);
    });
  });

  test('no remote-config read casts to a non-numeric type', () {
    // The recurrence guard. A `cfg[...] as bool?` compiles, passes review and
    // fails only in the field, months later, as "the flag does nothing".
    final bad = <String>[];
    final pattern = RegExp(r"""cfg\[['"][^'"]+['"]\]\s*\)?\s*as\s+(bool|int|String)\?""");
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final t = lines[i].trim();
        // Comments may quote the bad pattern — dsp_params.dart documents it.
        if (t.startsWith('//') || t.startsWith('*')) continue;
        if (pattern.hasMatch(lines[i])) bad.add('${f.path}:${i + 1}: $t');
      }
    }
    expect(bad, isEmpty,
        reason: 'Supabase sends double precision. Use cfgBool / cfgInt / '
            'cfgDouble from dsp_params.dart:\n${bad.join('\n')}');
  });
}

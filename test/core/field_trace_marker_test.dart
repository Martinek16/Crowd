import 'dart:io';

import 'package:crowd/core/field_trace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('field_trace_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('no marker: not armed', () {
    expect(FieldTrace.markerPresent(dir.path), isFalse);
  });

  test('trace_on file arms (Android adb touch)', () {
    File('${dir.path}/trace_on').createSync();
    expect(FieldTrace.markerPresent(dir.path), isTrue);
  });

  test('trace_on folder arms (iPhone Files app can only make folders)', () {
    Directory('${dir.path}/trace_on').createSync();
    expect(FieldTrace.markerPresent(dir.path), isTrue);
  });

  test('a similar name does not arm', () {
    File('${dir.path}/trace_on.txt').createSync();
    Directory('${dir.path}/trace_off').createSync();
    expect(FieldTrace.markerPresent(dir.path), isFalse);
  });
}

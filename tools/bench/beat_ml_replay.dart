import 'dart:convert';
import 'dart:io';

/// The beat model's recorded output for one track, laid over the feature maps
/// of its trace (rows: time, bpm, confidence, beat age, downbeat age).
class BmlReplay {
  BmlReplay(String path) {
    for (final l in File(path).readAsLinesSync()) {
      if (l.isEmpty) continue;
      final r = jsonDecode(l) as List;
      t.add((r[0] as num).toDouble());
      bpm.add((r[1] as num).toDouble());
      conf.add((r[2] as num).toDouble());
      beatAge.add((r[3] as num).toDouble());
      downAge.add((r[4] as num).toDouble());
    }
  }
  final t = <double>[], bpm = <double>[], conf = <double>[];
  final beatAge = <double>[], downAge = <double>[];
  int _i = 0;

  /// Adds the BeatML fields of the snapshot valid at [ms] to a feature map.
  void inject(Map<String, dynamic> m, int ms) {
    while (_i + 1 < t.length && t[_i + 1] <= ms) {
      _i++;
    }
    if (t.isEmpty || t[_i] > ms || bpm[_i] <= 0) return;
    final dt = ms - t[_i];
    m['bmlBpm'] = bpm[_i];
    m['bmlConf'] = conf[_i];
    m['bmlBeatAgeMs'] = beatAge[_i] + dt;
    if (downAge[_i] >= 0) m['bmlDownAgeMs'] = downAge[_i] + dt;
    m['bmlRunMs'] = 24.0;
  }
}

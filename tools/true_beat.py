# Where every swap landed against the TRUE beat of a generated signal.
#
#   python tools/true_beat.py tools/results/b1_128_openhat.show.w0.25.jsonl 128
#
# The golden trace's `t` is the file timeline (frame index * 21 ms, first frame
# at 21 ms), and gen_signals.dart puts the kick exactly on beat 0, 1, 2 ... so
# the true beats are known outright: k * 60000 / bpm. That removes the probe's
# own kick detector from the measurement, which is the point — on open-hat and
# house material the bands 0+1 rise is weak and the kick reference reports a
# miss that the ear does not hear.
#
# Two rows are printed: the raw offset and one with the median offset removed.
# A constant lag is pipeline latency and is corrected by the fire lead in the
# field; only the SPREAD around it says whether the swap is on the beat or on
# the "and".
import json
import statistics
import sys

path, bpm = sys.argv[1], float(sys.argv[2])
beat = 60000.0 / bpm

swaps = []
for line in open(path):
    line = line.strip()
    if not line:
        continue
    try:
        j = json.loads(line)
    except ValueError:
        continue
    if j.get('e') == 'swap':
        swaps.append(j['t'])

if not swaps:
    print(f'{path}  no swaps')
    sys.exit(0)


def signed(t):
    """Offset to the nearest true beat, in ms, in [-beat/2, +beat/2)."""
    r = t % beat
    return r if r <= beat / 2 else r - beat


raw = [signed(t) for t in swaps]
lag = statistics.median(raw)
comp = [signed(t - lag) for t in swaps]


def split(offs):
    """Share on the beat vs on the 'and'. Quarter-beat windows, so the two
    add up to 100 % and nothing falls between the stools."""
    on = sum(1 for o in offs if abs(o) <= beat / 4)
    return 100.0 * on / len(offs), 100.0 - 100.0 * on / len(offs)


on_r, and_r = split(raw)
on_c, and_c = split(comp)
tight = 100.0 * sum(1 for o in comp if abs(o) <= 60) / len(comp)

print(f'{path.split("/")[-1]:34s} bpm {bpm:5.1f}  swaps {len(swaps):4d}  '
      f'lag {lag:+6.1f} ms  raw on-beat {on_r:5.1f} % / and {and_r:5.1f} %  '
      f'comp on-beat {on_c:5.1f} % / and {and_c:5.1f} %  '
      f'within 60 ms {tight:5.1f} %  sd {statistics.pstdev(comp):5.1f} ms')

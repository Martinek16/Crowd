# Issue 165: guard for a long-steady tempo against 4/3 and 3/4 (not added)

Asked: after 45 s on one tempo, hold it for up to 30 s against a sudden 4/3 or
3/4 reading.

Built and tested (patch: project files, `patches/issue-165-tempo-guard.patch`),
then replayed on the published tempo of the phone logs from model builds (171+,
5.4 h; an approximation of the tracker, `/tmp` script): 44 holds, one reading
lasted past 30 s. Which tempo the loudness repeats at, in 20 s around each hold
(`tools/bench/tempo_from_loudness.py` method, weak evidence below about 0.55):

| loudness supports | holds |
|---|---|
| the new reading (the guard would keep a wrong tempo) | 16 |
| the steady tempo (the guard helps) | 5 |
| neither clearly | 23 |

Being steady for 45 s does not make a tempo right: in 47eed6d3 the steady one
was 91 where the music was 125, in e61ad69e 124 where it was 172. So the guard
is not committed (no flag without evidence for it). A guard needs a second
opinion from the sound itself, not from the model's own history.

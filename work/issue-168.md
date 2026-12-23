# issue-168: how far is a light change from the kick

Question: is the light late or early? Logs could not say: a change row carries the last
audio frame's time, and the webapp's `hoffr` compares a planned beat with a regular-onset
train that can lock to another hit (issue-163).

Added to the show log (numbers only, no sound, no setting):

- `kick` row, about 300 ms after each light change: `ko` = ms from the attack to the
  command (positive: command after the attack), `at` = the command on the log's clock,
  `of` = swap path, `k` = attack strength against the strongest of the last 2 s,
  `res` = frame spacing (the resolution), `n` = attacks that passed the threshold. No row when no clear attack is within
  250 ms before / 300 ms after.
- `model_load` event also carries `inLatMs` and `bufMs` (iOS).

Reading it: iOS back-dates each frame to its hop, so command after sound is about
`ko + inLatMs` (plus 0 to 11 ms). Do not add `bufMs`. `inLatMs` is only there when the model
loaded. Torch and screen delay after the command are still unmeasured.

Before averaging: keep `n` = 1 rows (with two attacks the nearest one may be an off-beat
note, and beyond about 100 ms the value flips to it), drop quiet rows by `rms` (the threshold
is relative, so noise makes rows too), and filter out `of` = fxk, wd, rest.

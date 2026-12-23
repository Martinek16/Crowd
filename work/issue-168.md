# issue-168: how far is a light change from the kick

Question: is the light late or early? Logs could not say: a change row carries the last
audio frame's time, and the webapp's `hoffr` compares a planned beat with a regular-onset
train that can lock to another hit (issue-163).

Added to the show log (numbers only, no sound, no setting):

- `kick` row, about 300 ms after each light change: `ko` = ms from the attack to the
  command (positive: command after the attack), `at` = the command on the log's clock,
  `of` = swap path, `k` = attack strength against the strongest of the last 2 s,
  `res` = frame spacing (the resolution). No row when no clear attack is within
  250 ms before / 300 ms after.
- `model_load` event also carries `inLatMs` and `bufMs` (iOS).

Reading it: frame times are stamped when the audio buffer is delivered, so the sound at
the microphone is about `bufMs + inLatMs` older than the stamp: command after sound =
`ko + bufMs + inLatMs`. Torch and screen delay after the command are still unmeasured.

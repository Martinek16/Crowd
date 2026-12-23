# issue-169: why Flash reads about +40 ms

Flash follows Basic's colour (`followBasic`), so it changes `lead` ms before the beat, as
Basic does. Its telemetry said the change was meant for that moment (`leadMs` 0), so Flash's
planned beat sat `lead` early and `hoff50` / `hoffr50` read about one lead higher than
Basic's for the same timing. A measuring fault, not a later or earlier light: Flash and
Basic offsets from 185 to 187 are not comparable, and no lead setting should be changed for
Flash on them.

Fixed (telemetry only, nothing visible changes): Flash reports Basic's applied lead;
`beat_sample.lead` is filled for Flash and Pulse (the learned lead as used); `remote_cfg` carries `sfl` (the lead the show starts
from) and `sfll` (1 = the phone's learned value replaced the row's, `learn_lead_enabled`).

Not proven: the size of the shift on a phone (nearest-onset matching moves less than the
lead). The `kick` rows of 188 (issue-168) measure both effects the same way.

Flash's webapp offsets and score may move in 188 with no change in the light.

## Reading one round of 188 shows

Per effect, from the show log: `kick` rows (read as in issue-168), `of` = swap paths (Basic), `fx`
(Flash), `pu` (Pulse): median `ko` + `inLatMs` = ms the command came after the sound
(negative: before). Compare with the lead in `beat_sample.lead`. Torch and screen have their
own delay after the command, which no log sees: that needs a video.

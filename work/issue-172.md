# issue-172: the microphone stopped for 4.9 s (188)

Basic b25da21a at 33:08 and Flash e8f1d06d at 17:36, at exactly 11:10:00 and 11:30:00 local:
no frames for 4.9 s, the screen's watchdog restarted capture (`no_frames_4s`). No
interruption is recorded, the cause is unknown.

The restart empties the on-device model and resets the native DSP. After it, Flash
published 194, 107, 150, 87 BPM for 48 s on unchanged music (Basic was right after about 4 s).

- Log (always, iOS): `audio_diag` on each watchdog timeout: engine running, other audio,
  the last 8 interruption / route / engine-configuration notes with their time. An
  unobserved `AVAudioEngineConfigurationChange` stops the engine silently and is one
  candidate. Nothing reacts to it yet.
- `fe_gap_keep_tempo` (default 0, not in the live row): after a hole of 1.5-30 s publish the
  tempo from before it until the model has agreed with it for 1 s, or has held another one
  for 5 s, at most 30 s. Only the tempo is kept; the grid's phase is not.

The Swift part has not been compiled. Not proven on a phone.

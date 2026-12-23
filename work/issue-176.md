# issue-176: bring the microphone back sooner (iOS)

All five 188 dropouts began 0-1.5 s after a round clock time (11:10, 11:30, 13:30, 14:05, 14:40),
so something scheduled on the phone, not heat, stops the frames. Users will have such things
too. Today only Dart's watchdog notices, after 4 s, and its stop/start also empties the model.

`native_audio_fast_restart` (default 0, not in the live row), iOS only:

- after 1 s without a frame, or at once when `AVAudioEngineConfigurationChange` left the engine
  stopped, restart capture natively (the path used after an interruption; the model is kept);
- one try per stall and at most one per 3 s; the 4 s watchdog stays behind it;
- never while CallKit lists a call that has not ended, ringing included, or in the background;
- a gap over 1 s is logged as `audio_diag`, because the watchdog no longer sees it.

Also, whatever the flag says: the restart after an interruption no longer installs a tap while
the input has no sample rate (that raises and would crash).

The Swift has not been compiled (builds are stopped). Not proven on a phone.

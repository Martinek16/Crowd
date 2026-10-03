# real_fotf_edm_detection_mode

Real recording (not synthetic). Downloaded 2026-10-02.

- **Title:** EDM Detection Mode
- **Artist:** Kevin MacLeod (incompetech.com)
- **Source page:** https://incompetech.com/music/royalty-free/ (ISRC USUAN1500026; catalog entry in https://incompetech.com/music/royalty-free/pieces.json)
- **Direct file:** https://incompetech.com/music/royalty-free/mp3-royaltyfree/EDM%20Detection%20Mode.mp3
- **License:** CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), per https://incompetech.com/music/royalty-free/faq.html. Attribution: "EDM Detection Mode Kevin MacLeod (incompetech.com) Licensed under Creative Commons: By Attribution 4.0"
- **Tests coverage item:** 10 (steady four-on-the-floor control, 128 BPM)
- **Source file:** `source.mp3` (365.7 s, 44100 Hz, 2 ch)
- **audio.wav:** 48 kHz, 16-bit PCM, mono (mean of channels), window **140-290 s** of the source (offset 140 s, 150.0 s).

## Rough structure (times in the SOURCE file unless stated)

Catalog bpm 128 (librosa 129.2, flat from ~50 s); catalog text: theme change ~2:00, another ~3:30. Short break / level dip ~105-128 s (before the window). Window 140-290 s = steady beat; the 3:30 change lands ~70 s into audio.wav.

Structure comes from tags / uploader text plus an automated librosa check (10 s RMS, HPSS percussive
share, local tempo). Nobody has listened to it yet - check reference.png after `make reference`.

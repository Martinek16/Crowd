# real_piano_entertainer

Real recording (not synthetic). Downloaded 2026-10-02.

- **Title:** The Entertainer (Scott Joplin, performed by Kevin MacLeod)
- **Artist:** Kevin MacLeod (incompetech.com)
- **Source page:** https://incompetech.com/music/royalty-free/ (ISRC USUAN1900059; catalog entry in https://incompetech.com/music/royalty-free/pieces.json)
- **Direct file:** https://incompetech.com/music/royalty-free/mp3-royaltyfree/The%20Entertainer.mp3
- **License:** CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/), per https://incompetech.com/music/royalty-free/faq.html. Attribution: "The Entertainer Kevin MacLeod (incompetech.com) Licensed under Creative Commons: By Attribution 4.0"
- **Tests coverage item:** 1 (solo piano, steady tempo)
- **Source file:** `source.mp3` (193.4 s, 44100 Hz, 2 ch)
- **audio.wav:** 48 kHz, 16-bit PCM, mono (mean of channels), window **0-150 s** of the source (offset 0 s, 150.0 s).

## Rough structure (times in the SOURCE file unless stated)

Solo piano rag (catalog: instruments Piano, bpm 184 = eighths). Stride left hand gives a steady pulse; librosa local tempo ~96-105 (quarter level), stable from ~90 s. No drums. Not a ballad - covers the steady-piano case only.

Structure comes from tags / uploader text plus an automated librosa check (10 s RMS, HPSS percussive
share, local tempo). Nobody has listened to it yet - check reference.png after `make reference`.

# Bundled Sound Licenses

Every audio file shipped with claude-notify is an **original work** created
specifically for this project by synthesizing pure sine-wave partials with a
short attack + exponential-decay envelope. **No third-party, commercial, or
copyrighted audio was used or sampled.**

All bundled sounds are dedicated to the **public domain under
[CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/)**.
You may use, modify, and redistribute them for any purpose without attribution.

## Files

| File | Description | Duration | License |
| :--- | :--- | :--- | :--- |
| `sounds/default.wav` | Warm C-major triad | ~0.65s | CC0 1.0 |
| `sounds/complete/success.wav` | Rising major arpeggio (C–E–G–C) | ~0.80s | CC0 1.0 |
| `sounds/complete/victory.wav` | Two-chord fanfare | ~1.00s | CC0 1.0 |
| `sounds/complete/chill.wav` | Soft Cmaj7 pad | ~1.30s | CC0 1.0 |
| `sounds/attention/attention.wav` | Gentle two-tone rising ding | ~0.55s | CC0 1.0 |
| `sounds/attention/notification.wav` | Single soft bell (A5) | ~0.55s | CC0 1.0 |
| `sounds/attention/alert.wav` | Three quick pulses | ~0.50s | CC0 1.0 |
| `sounds/error/error.wav` | Descending low two-tone | ~0.65s | CC0 1.0 |

Format: 16-bit PCM WAV, 44.1 kHz, mono. WAV/PCM is used because it plays on every
supported audio backend (Windows MediaPlayer/SoundPlayer, macOS `afplay`, Linux
`aplay`/`paplay`) with **no codec dependency**.

## Reproducibility

The sounds are generated deterministically. To rebuild them from source:

- Windows: `powershell -File tools/generate_sounds.ps1`
- macOS / Linux: `sh tools/generate_sounds.sh`

Both generators produce byte-identical output.

## Custom sounds

Any audio **you** add with `claude-notify add` remains **yours** and is stored in
your user data directory — it is never bundled, uploaded, or redistributed by
this plugin. You are responsible for the licensing of audio you add.

# Shipper Simulator — Audio V2 Pack (`assets/audio_v2/`)

High-quality, original **CC0-1.0** procedural audio pack built for **Godot 4.8** (`AudioStreamOggVorbis`).

## Format & Mastering Standards

- **Container / Codec:** OGG Vorbis (`libvorbis -q 7`, high quality)
- **Sample Rate:** 48,000 Hz
- **Channels:**
  - `motorbike/` (12 files): **Mono (1 ch)** — suitable for `AudioStreamPlayer` / `AudioStreamPlayer3D` spatialization
  - `gameplay/` (11 files): **Mono (1 ch)** — crisp UI & gameplay feedback
  - `ambience/` (10 files): **Stereo (2 ch)** — wide, mono-compatible environmental beds
- **Loudness & Headroom:** Balanced per category, DC-removed, peak ceiling ≤ `-1.5 dBFS` pre-encode (zero clipping post-decode).
- **Looping:** All engine layers (`bike_engine_idle`, `bike_engine_slow`, `bike_engine_fast`), all 10 `ambience/*` beds, and `sfx_phone_ring` are mathematically seamless loops verified post-OGG decode.
- **No Music:** Zero background music or commercial samples.

## Engine Speed Blending Guide

Use the three seamless mono engine loops together with smooth volume crossfading and subtle `pitch_scale` modulation:

| Layer | File | Base Firing Rate | Recommended Speed Range |
|---|---|---|---|
| Idle / Garanti | `motorbike/bike_engine_idle.ogg` | 15.0 Hz | 0 – 18 km/h |
| Slow Cruise | `motorbike/bike_engine_slow.ogg` | 32.0 Hz | 12 – 45 km/h |
| Fast Cruise | `motorbike/bike_engine_fast.ogg` | 58.0 Hz | 38 – 85 km/h |

See `manifest.json` for full per-file metadata (duration, channels, loudness, loop flags, source, and license) and `THIRD_PARTY_NOTICES.md` for licensing details.

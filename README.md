# Space On Spike

A small macOS app that presses **Space** for you in two situations:

1. **Timer:** every ~60 seconds, with random jitter.
2. **Audio spike:** shortly after a sudden loud sound on the audio input it watches (normally your computer's own sound via BlackHole).

Every threshold can be changed live with sliders. Settings are remembered between launches.

## How it works

The app reads audio in ~50 ms blocks and computes each block's loudness (RMS). It keeps a **baseline**, a running average of the last ~1 second of loudness, and treats a block as a **spike** when:

```
loudness > max(baseline × Spike ratio, Min level)
```

and no cooldown is active and no spike press is already pending.

When a spike fires:

- It waits a random delay between *Press delay min* and *Press delay max*, in 0.05 s steps, then presses Space.
- New spikes are ignored for *Spike cooldown* seconds.

Separately, the timer presses Space every *Timer interval* ± *Timer jitter* seconds, whether or not there were spikes.

After **any** Space press (timer or spike), spikes are ignored for *Skip after any press* seconds, so the app doesn't react to the sound its own press caused.

Because the baseline keeps adapting, steady loud audio (music, a game) becomes the new normal and stops triggering. Only a sudden jump above it does.

Space is sent as a system-wide keypress, so it goes to whichever app is in front.

## Setup

### 1. Capture system audio (BlackHole)

macOS can't record its own output directly, so route it through a virtual device:

```bash
brew install --cask blackhole-2ch   # needs your password
sudo killall coreaudiod             # or reboot, so the driver loads
```

Then create a Multi-Output device (your speakers + BlackHole 2ch) and make it the sound output. Either do it by hand in **Audio MIDI Setup** (**+** > Create Multi-Output Device, tick your real output and BlackHole 2ch, real output as primary, drift correction on BlackHole) or run:

```bash
swift setup-multi-output.swift
```

This builds the device from your current default output + BlackHole and sets it as the default output. The volume keys don't work on a Multi-Output device, so set volume on the speaker or in the app. To go back, pick your normal output in System Settings > Sound.

If you'd rather use a microphone that hears your speakers, just pick it in the app instead, but it also reacts to room noise.

### 2. Build and run

```bash
./build.sh
open SpaceOnSpike.app
```

On first Start, allow **Microphone** and **Accessibility** when macOS asks. Without Accessibility the app runs but no Space presses are sent. You can re-enable them in System Settings > Privacy & Security.

### 3. Use it

Pick the input (BlackHole 2ch is selected by default) and press **Start**. The log shows each spike and each press.

## Tuning

The meter shows the current loudness (green, red when it's above the threshold). The orange line is the current spike threshold. The scale is square-root so quiet sounds stay visible. Play your typical audio and watch where the bar sits relative to the orange line.

| Slider | Default | What it does |
| --- | --- | --- |
| Timer interval | 60 s | Average time between timer presses. |
| Timer jitter (±) | 30 s | Random offset added to each interval (never less than 1 s total). |
| Spike ratio | 3× | How many times louder than the baseline a block must be. Lower = more sensitive. |
| Min level | 0.005 | Absolute loudness floor. Stops tiny noises from counting as spikes when the baseline is near zero. |
| Press delay min / max | 0.5 / 1.5 s | Range for the random delay between a spike and its press. |
| Spike cooldown | 3 s | Ignore new spikes for this long after one fires. |
| Skip after any press | 2 s | Ignore spikes for this long after any Space press. |

Quick guide:

- **Misses quiet sounds:** lower *Min level* first, then *Spike ratio*.
- **Fires on small blips:** raise *Spike ratio*, then *Min level*.
- **Fires repeatedly on one loud event:** raise *Spike cooldown*.
- **Reacts to its own press sound:** raise *Skip after any press*.
- **Want a fixed delay:** set *Press delay min* and *max* to the same value.

## Troubleshooting

- **Meter doesn't move:** the sound isn't reaching the chosen input. Check that the Multi-Output device is your current output and that BlackHole 2ch is selected in the app.
- **Spikes logged but nothing is pressed:** Accessibility permission is missing for the app.
- **"microphone permission denied" in the log:** allow SpaceOnSpike under Privacy & Security > Microphone.
- **Rebuilding resets permissions:** the app is ad-hoc signed, so macOS may ask again after a rebuild.

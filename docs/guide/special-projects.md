<!-- Each section needs its feature PR merged. Sonar #66 and Block City #69 are open; the rest are planned and have no code yet: delete their sections until they exist. -->
# Special projects

Special projects are the fringe tools: things your PC's own hardware can do that most people don't know about, like the WiFi radar. They are fun and sometimes useful, but they are not measuring instruments. Every one is labelled as **preview** or **experimental** and says what it can't do.

## Rules every special project follows

- **Your PC and your own surroundings only.** Nothing that tracks other people's devices or identities, nothing through walls, no sniffing anyone's traffic.
- **Nothing is recorded or sent.** Audio, signal and camera data are turned into numbers in memory and dropped. Nothing is uploaded.
- **Permission is asked in plain words, never silently**, and there is always a **Stop** button. Stopping, leaving the screen or closing the app turns the sensor off, and the screen shows when a microphone or camera is in use.
- **Reversible and safe:** read-only, or easy to undo. No driver unless you opt in. No flashing, no overclocking, no voltage changes.
- **Honest about limits:** each says what is a measurement and what is a demonstration.

## What you may be asked to allow

| Prompt | Why | What Lathe does with it |
|---|---|---|
| **Location** (Windows) | Windows only lets apps scan Wi-Fi networks when location is on. | The radar reads signal strength only. It doesn't find where you are or send anything. |
| **Microphone** | Desk sonar listens for the echo of its tone. | Sound becomes numbers immediately. Never saved, never played back, never sent. |
| **Camera** (planned) | A webcam presence check would compare frames. | Frame differences only. No faces, no pictures saved or sent. The camera light will be on, and Lathe says so up front. |
| **Administrator rights** | Some reads (restore points, services, some drive counters, power diagnostics) need them. | Lathe asks and says why. It never asks silently. |
| **Join "Performance Log Users"** (planned) | Frame-rate capture for an in-game strip needs it. | One time, with a prompt, never silent, and opt-in. |

## Available now (preview)

### WiFi radar
Senses movement near the PC from how your Wi-Fi signal wobbles. See [WiFi radar](radar.md). Limits: it senses movement, not people, and can false-alarm on a noisy link.

## In open PRs (experimental)

### Desk sonar
Uses a tone above most people's hearing from your speaker and the microphone to notice movement near the desk. See [Desk sonar](desk-sonar.md). Limits: depends on speaker, mic and room; pets can hear the tone; headphones don't work; a still person can look like an empty room.

### Block City
A small voxel city used as a GPU load test for the fan test. See [Block City](block-city.md). Limits: a load test, not a score; its FPS says nothing about real games.

## Planned (nothing to try yet)

These are approved ideas, in the order the team plans to build them. None of them is in a release, and each will get its own page when it lands.

- **Mouse report-rate tester:** your mouse's real report rate and the gaps between reports. Indicative only: Windows may batch reports at very high rates.
- **Monitor "why can't I pick 144 Hz":** reads the monitor's own capability data and gives hints (cable, dock, KVM). It never edits it.
- **Who woke my PC:** reads Windows' wake records and gives a plain guess, labelled as a guess.
- **Bluetooth nearby (your own devices):** signal strength of paired devices. Coarse; not distance.
- **Power draw estimate:** the CPU and GPU only, labelled "parts only, not wall power".
- **Display frame-pacing pattern:** a test pattern with the expected intervals and a guide for checking with a phone camera. The on-screen test can't prove skipped refreshes.
- **Sound spectrum, temperature you can hear, webcam presence, GPU memory growth watcher, DPC/ISR report:** later, each with the same rules.

Items sent back or dropped: Wi-Fi breathing detection (needs special software on Windows) and webcam heart rate (the accuracy claims weren't supportable).

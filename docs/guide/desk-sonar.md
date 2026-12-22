> **Not released yet.** Desk sonar is in an open pull request (#66) and is not in the app today.

# Desk sonar (experimental)

Desk sonar notices movement near your desk using only your PC's speaker and microphone. It is **experimental**: results depend on your speaker, microphone and room, and it has not been tried on real hardware yet. Open it from the sidebar under **Desk sonar** (next to the WiFi radar).

## How it works

Your speaker plays a steady tone above what most people can hear (near 20 kHz). Your microphone hears the tone directly and as echoes off the desk, the walls and whoever is sitting there. Echoes off something still stay constant. Echoes off a person (breathing, typing, shifting) keep changing a little. Lathe measures how much they change compared with a quiet room and says whether something is moving near the desk.

## Before you start

- **Pets can hear the tone.** Keep it away from cats and dogs.
- It needs **speakers, not headphones**, and a microphone. Some headsets and Bluetooth speakers can't play or hear a tone this high; Lathe says so if so.
- Tick **"Use my microphone and speaker for this"** to enable **Start sonar**. Windows may ask for microphone permission.

## Using it

1. Press **Start sonar**. The screen shows **Microphone in use** the whole time it runs.
2. It spends 30 seconds **learning your quiet room**. Step away from the desk.
3. Then it shows **Nobody near** or **Someone is here** (movement near the desk in the last few seconds), with a **Last 60 seconds** strip.
4. **Sensitivity** (Low to High) sets how small a movement counts. **Tone volume** (Quiet to Max) sets how loud the tone is; start quiet.
5. **Recalibrate** relearns the quiet level (step away first). Do it after moving the speaker or the microphone.
6. **Stop** ends the tone and releases the microphone. Leaving the screen or the app does the same.

**Tone strength** (dB) is how loudly the microphone hears the tone. If it can't hear it at all, the screen says **No signal** and "Can't hear the tone. Check the speaker volume and that the speaker isn't muted." It never says "Nobody near" when it can't hear the tone.

## Privacy

The sound is turned into numbers straight away and dropped. **Nothing is recorded, saved or sent anywhere**, and the microphone is never played back.

## What it can and can't tell you

It notices movement close to the PC, such as sitting down, breathing, typing or leaning. Someone holding perfectly still, or a fan, a pet or a door nearby, can fool it. It can't tell who or how many. It is a movement sensor, not person detection.

## If it can't start

- **The microphone is blocked:** allow it for this app in Windows Settings > Privacy & security > Microphone, then start again.
- **No microphone found:** plug one in or turn it on.
- **This sound setup can't play or hear a tone this high:** try speakers instead of a headset.

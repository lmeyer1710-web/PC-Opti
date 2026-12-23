# Glossary

Plain words for terms Lathe uses.

**Automatic fixes.** Up to four settings Lathe can fix after a scan: crash recording off, and the DHCP Client, DNS Client or Windows Event Log service disabled. Never on the first scan of a PC. See [Full scan](scan.md).

**Baseline (benchmarks).** An earlier run to compare a later one against.

**BIOS.** The firmware that starts the PC. Lathe shows BIOS steps for settings like Resizable BAR but doesn't change the BIOS itself.

**Calibrate / Recalibrate (radar, sonar).** Let the sensor learn how steady a quiet room is, so it can tell movement from normal wobble. Do it again after moving the PC, router or speaker.

**Claude (optional).** An AI service you can ask to explain scan findings, using your own API key, after you've seen the exact text it would get. It gives opinions and runs nothing.

**Command center.** Lathe's direction: one place for the PC's status, games, tools, fans and history, rather than only a tweak list. See [Finding your way around](navigation.md).

**Crash dump.** A file Windows writes when it blue-screens, used to find the stop code. Lathe reads the header only and never uploads it.

**dBm.** The unit for Wi-Fi signal strength. Closer to zero is stronger: -50 is strong, -80 is weak.

**DLSS, FSR, XeSS.** Upscaling technologies from NVIDIA, AMD and Intel. Games ship their own library files for them. See [Game upgrades](game-upgrades.md).

**DPC/ISR.** How long drivers hold the CPU. A planned report lists which drivers used the most time.

**ETW (Event Tracing for Windows).** Windows' built-in way to record what programs and drivers are doing, including when each frame is shown. Planned frame-rate capture would use it, with a one-time prompt to join the "Performance Log Users" group. Never silent, and opt-in.

**EDID.** The data a monitor tells the PC about its own capabilities.

**Evidence (scan).** The readings behind a finding, which you can open to check.

**Finding.** One thing the scan noticed, with a plain title, how sure it is and its evidence.

**Frame time.** How long each frame takes. Steady frame times feel smoother than a higher average with spikes.

**1% low / 0.1% low.** The frame rate of the slowest 1% (or 0.1%) of frames. A better sign of stutter than the average.

**Hash (SHA-256).** A fingerprint of a file. If it matches the expected one, the file is the file. Lathe uses hashes to check update installers and upscaler files.

**Hybrid GPU.** A laptop or PC with two graphics chips (usually one built into the CPU and one separate). Windows chooses which one runs each game; Lathe reads that choice and doesn't change it.

**Health check.** The quick check of the usual suspects. The **Full scan** is the deeper one.

**Ignore (a finding).** Telling Lathe to stop raising a finding, with a reason and an optional date to look again. It stays listed, and comes back if it gets worse. The scan can do this since 0.9.2; the button isn't in the app yet.

**Load test.** A test that keeps a part busy to watch temperatures and fans. Block City is one. It isn't a score.

**Memory Integrity.** A Windows security feature that blocks malicious drivers. Lathe lists it as optional and never advises turning off security features to gain speed.

**Noise (benchmarks).** Normal run-to-run variation. "Did it help?" only calls a change real if it's bigger than the noise measured on your own runs.

**Preview.** Lathe's label for pre-release software, and for features that haven't been run on a range of real PCs.

**Resizable BAR.** A BIOS setting that lets the CPU address all of the GPU's memory at once. Some games gain a little.

**Restore point.** A Windows System Restore snapshot. Rolls back system settings and drivers, not your files. See [Undo and restore points](undo-and-restore.md).

**Revert.** Puts one logged change back.

**Rule (scan).** A fixed check that compares facts to a known problem.

**SmartScreen.** Windows' reputation check. It warns on installers that aren't code-signed yet, including Lathe's.

**System Protection.** The Windows setting that allows restore points. If it's off, Lathe can't make one and won't apply automatic fixes.

**Shader cache.** Compiled graphics code a GPU driver saves so a game doesn't recompile it each time. A too-small or cleared cache can cause stutter the first time you see a scene. A planned check will advise only; Lathe never deletes it by default.

**Support report.** A redacted summary of the PC you can preview and save to share when asking for help. Names, addresses and serial numbers are removed. In Health check, 0.9.3 shows it in a preview dialog before you save it.

**Tweak.** One change in Optimizations, such as a registry value or a service setting. Each shows its exact change and risk.

**VRAM.** The graphics card's own memory. A game that needs more than the card has can stutter badly.

**Wear (drives).** How much of a drive's rated write life is used, as the drive reports it.

**WHEA.** Windows' name for hardware error reports, such as a CPU or memory fault. Lathe counts them in its hardware error check.

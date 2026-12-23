# FAQ

## Is Lathe safe to run?
It is preview software. The scan only reads. Changes happen only after you confirm a list of exact changes (or, for four documented settings, after a scan at the Automatic fixes level you chose), a restore point is made first by default, and every change is logged with a Revert. Little of it has run on real PCs yet, so try it on a PC you can restore. See [Undo and restore points](undo-and-restore.md).

## Why does Windows say "Windows protected your PC"?
The installer isn't code-signed yet, so SmartScreen doesn't know the publisher. Click **More info**, then **Run anyway**. GitHub shows a SHA-256 for each release file if you want to check the download first. A code-signing plan exists; it needs a certificate that doesn't exist yet.

## Will it make my games faster?
Lathe makes no promise of more frames. Some tweaks help some PCs a little, and some do nothing. Benchmarks is meant to compare your own runs before and after and say when a change is within normal noise, but it can't capture frame rates yet, so use a tool like PresentMon for now.

## What does the scan send anywhere?
Nothing, unless you turn on "Ask Claude" and save your own API key. Then you see the exact text first, with your name, PC name, Wi-Fi names, addresses and serial numbers left out, and you press Send or Skip. See [Full scan](scan.md).

## Does Lathe upload my crash dumps or logs?
No. Only the short text you approve in the Claude preview can leave the PC, and only if you choose it.

## What can Lathe fix by itself?
Four settings: crash recording off, and the DHCP Client, DNS Client and Windows Event Log services disabled. Never on the first scan of a PC, never while a game runs, always after a restore point, and each can be undone. Choose "Ask first" or "Off" in Settings > Scanning > Automatic fixes. See [Full scan](scan.md#automatic-fixes-next-release-not-in-085).

## I undid a fix. Will it come back?
No. An undone automatic fix goes on "Settings Lathe leaves alone" (Settings > Scanning), and Lathe won't apply it by itself again.

## How do I undo something?
For one change: **Restore & log > Changes > Revert**. For everything since a point in time: **Restore points > Restore**. Restoring restarts Windows, keeps your files and removes programs installed after that point.

## Why was no restore point made?
System Protection (System Restore) may be off for your system drive. Turn it on in Windows: Start > "Create a restore point" > Configure. Windows also limits restore points to one per 24 hours; Lathe lifts that limit only long enough to make its own, then puts it back.

## Does the WiFi radar spy on people?
It senses movement from how your Wi-Fi signal wobbles. It can't tell who, how many or where. It stays on your PC, never reads or sends network names, and needs no administrator rights. See [WiFi radar](radar.md).

## The radar says "Wi-Fi can't be read".
Windows only allows Wi-Fi scanning with location access on (Settings > Privacy & security > Location, including "Let desktop apps access your location"), and the PC needs a Wi-Fi adapter that's switched on.

## Does Lathe update itself?
It checks at each start and tells you in Settings. Installing automatically is off by default; **Install now** does it on request. 0.6.x to 0.8.0 can't update themselves: install a newer version by hand. See [How updates work](../updates.md).

## Why is it still called PC-Opti in places?
The project was renamed Lathe. The installer file, install folder (`%LOCALAPPDATA%\PC-Opti`) and the GitHub repository keep the old name for now so existing installs keep updating.

## Will it work on AMD or Intel GPUs?
It was built for an NVIDIA GPU with an AMD CPU. The scan, restore points, Wi-Fi checks and most Windows tweaks aren't tied to that, but NVIDIA-specific tweaks and the GPU slowdown check are. Treat other combinations as untested.

## Is there a Mac or Linux version?
No. Windows 10 and 11 only. In a browser, the app shows labelled sample data.

## Where do I report a problem?
Open an issue at <https://github.com/lmeyer1710-web/PC-Opti/issues>. Don't paste a Claude API key or your Wi-Fi name. The scan's report can be copied without names or addresses.

> **Partly released.** The GPU slowdown check is on main. **Drive health** (PR #52) and **Slower startups** (PR #64) have not landed yet: those two sections describe checks that don't exist in the app today.

<!-- Drive health needs PR #52; slower-startup check needs PR #64. GPU slowdown is on main (#56). -->
# Checks the scan makes

The scan reads facts from your PC and applies fixed rules to them. Each rule says what it saw and how sure it is. A rule that can't read what it needs says "not checked" instead of passing.

## Drive health

Reads each drive's own health report, its count of uncorrected read/write errors and how much of its rated wear is used. It raises **"A drive reports a problem"** when:

- the drive's health status is Warning or Unhealthy, or
- it reports any uncorrected media errors, or
- 90% or more of its rated wear is used.

What it can't tell you: a drive can fail without warning, so keep backups whatever the result. Some of these counters need administrator rights; without them the check says it could not read them and does not report the drive as fine. Lathe doesn't repair drives and doesn't format or move data.

## Slower startups

Compares the last three Windows start times with the earlier ones in the last 30 days (it needs at least three earlier starts). It reports "slower" when the newest three took at least half as long again **and** at least 20 seconds more, using medians so one odd start changes nothing. It says startup got slower, not why. The Timeline (see [What changed since it was fine](timeline.md)) is the next place to look: a driver, Windows update or new startup program close to when it began.

## GPU slowdown

For an NVIDIA graphics card, reports when the card says at the moment of the scan that it is slowing itself down because of heat or a power fault. Result: **"The graphics card was slowing itself down"**. This is a snapshot of one moment, not a history. A card that runs hot under load does this to protect itself, so a result while idle matters more than one in the middle of a game. Check cooling and dust before anything else.

## What is preview

These checks were built against recorded and invented data. None has been compared with a wide range of real PCs.

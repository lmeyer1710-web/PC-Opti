# How Lathe decides how serious a finding is

Every finding in the scan has one of three levels. The level comes from a written table in the code, one line per check, and a test keeps the table and the checks in step. A check can't be added without a level and a reason.

## The three levels

- **High (shown as a problem):** kept for things known to lose work or data, or hardware faults the PC itself reported. Nothing else is allowed to be high.
- **Worth a look (warning):** a clue, a setting, a network symptom or a trend. It may matter, but it is not proof of a fault.
- **Information:** noted, but it may be on purpose or rests on a weak source. It never asks you to act.

## What earns High

- Windows recorded a blue screen in the last 30 days.
- Two or more restarts with no crash record and no power-button press.
- Two or more restarts that ended with the power button (a freeze).
- A fatal hardware error record in the last 30 days.
- Three or more drive retry events in a week.
- The drive's own health, error count or wear status is outside normal.

## What is Worth a look

- Crash recording is off, so the next crash would leave nothing. A setting, not a fault.
- Three or more corrected hardware errors in a week. Windows fixed each one.
- Three or more graphics driver timeouts in a week, or a graphics timeout override.
- A one-moment snapshot of the graphics card slowing itself down.
- Wi-Fi: drops that came with a driver reason, shortly after waking, with power saving on, or at least doubled since a driver change. These are clues about timing, not proof.
- A probe to the router or internet that did not answer. The fault is past the PC.
- A service that is disabled (some are off on purpose), a boot option Windows does not use by default, or Driver Verifier being on (a test tool).
- A battery whose full-charge capacity is under 70% of its design capacity. Ordinary wear, not a fault.
- The last three starts took half as long again as before.
- A first failure within 72 hours of a change Lathe made. A flag to look, not a verdict.
- The Windows drive has under 11 GB free, below what Microsoft says feature updates typically need.

## What is Information

- Windows lists a higher refresh rate for your screen than the one set.
- Three or more failed update installs in 14 days. The source is a weak archive page.
- Windows Security skips a game library folder. That may be on purpose.

## Two guarantees

- One corrected or informational event can never raise a finding to High.
- A finding's level is about how sure the evidence is and what is at stake. It is not a performance number and not a promise that fixing it makes games faster.

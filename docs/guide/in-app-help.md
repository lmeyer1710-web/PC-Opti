# In-app help text (copy for the screens)

Proposed wording for the new screens, in Lathe's voice: short, plain, no promises of speed. For the engineer or designer to paste into the screens when their PRs land. Each line is one string; "Where" says which component. None of it changes code until someone puts it in.

## Home (PR #63)
- Empty/unchecked sentence: **Nothing has been checked yet.** Button: **Run health check**.
- Hint under "Needs a look": **Problems first. The rest are in Health check.**
- Hint on "Where points are lost": **The score is Lathe's own measure of how many known issues are fixed. It is not a performance number.**
- Restore point button, success: **Restore point created.** Failure: **Couldn't create a restore point. System Protection may be off.**

## Games (PR #62)
- Page context: **One page per game: its profile, its upscaler files and its crashes.**
- Crashes, none: **No crashes recorded for this game.** With crashes: **A clue, not a verdict.**
- Upgrades, none: **No upscaler files found in this game.**
- Online game: **Online game, left alone. Anti-cheat can treat changed files as tampering.**
- Preview drawer intro: **Newer files sometimes look better and sometimes break a game. Lathe makes no promise about speed or quality. The old file is backed up first, and Restore puts it back.**
- Restore refused: **The game updated this file since, so Lathe leaves it alone.**

## Timeline (PR #43)
- Empty: **Nothing recorded yet. Changes show up here after your next health check.**
- "Since it was fine", no scans: **No scans yet. Run a health check, then come back and mark the one from when everything worked.**
- Approximate row: **Found between two scans, so the exact time is not known.**
- Nothing changed: **Nothing has changed since then. That points away from a software change.**
- Reapply dialog: **This sets the change again. A restart may be needed. Each change is logged and can be reverted.**

## Scan results (PRs #52, #64)
- Drive: **A drive reports a problem.** Detail: **This is what the drive says about itself. A quiet drive can still fail without warning, so keep backups either way.** Not checked: **Couldn't read the drive's counters without administrator rights. Not checked, not passed.**
- Startup: **Starting Windows has become slower.** Detail: **The last three starts took at least half as long again, and 20 seconds more, than the earlier ones. This says it got slower, not why. See Timeline for what changed around then.**

## Benchmarks (merged, PR #33)
- Needs a repeat: **One run on each side can't tell a real change from noise. Record each setup twice.**
- Footer: **A few percent is normal between runs of the same game. Use the same spot, the same settings and a quiet PC.**

## Settings: Automatic fixes (merged)
- Level hints are already in `LEVEL_HINT`. Add under the select: **The first scan on a PC never fixes anything by itself. A restore point is made first, and every fix has Undo.**

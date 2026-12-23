# Undo and restore points

Lathe is built so that every change it makes can be seen first and put back after. There are three layers: a list of exact changes before you apply, a log with a **Revert** for each change, and Windows **restore points** for the whole PC.

## Applying tweaks

On **Optimizations**, tick the tweaks you want and press **Apply selected**. Before anything changes, a window lists every change it will make (the registry value, service or setting, what it is now and what it will be). Anything that edits the registry or a service needs your confirmation there. Tweaks marked as risky say so, and you can read what a tweak does before choosing it.

In that window, **Create restore point first** is ticked by default. Leave it ticked unless you have a reason not to. The default is also set under Settings > "Restore point before changes".

An applied tweak shows as Applied and has its own **Revert**.

## The change log

![Restore and log screen](../img/08-restore-and-log.png)
_Screenshot from the browser preview with sample data._

**Restore & log** keeps a timestamped log of every registry and setting change Lathe has made, with what it was before and what it is now. Each line has a **Revert** that puts that one value back. A reverted line is greyed out.

Use this for "I changed one thing and want it back".

## Restore points

A restore point is a Windows System Restore snapshot. It lets you roll the PC's settings and drivers back to how they were at that moment. It doesn't touch your documents or photos.

- Lathe creates one named **"PC-Opti: before …"** each time you apply changes with the box ticked.
- **Restore & log** (Restore points tab) lists the restore points Windows has and labels each as made before a change, daily or manual. **Create restore point** makes one by hand.
- **Restore this PC** rolls back to a chosen point. It asks you to confirm first, then Windows restarts and returns system settings to that point. Your files aren't touched, but programs installed since then are removed. Save your work first.

### If no restore point is made

System Protection has to be on for your system drive. If it is off, Windows can't make restore points and you'll see an error instead of a new point. Turn it on in Windows: Start > "Create a restore point" > select the drive > Configure > Turn on system protection.

Windows normally limits restore points to one every 24 hours. Lathe lifts that limit just long enough to make the one it needs, then puts it back exactly as it was, even if it was never set. If the app is closed mid-way, it restores the setting the next time it starts.

### Making one by hand first

Before a big session of changes, press **Create restore point** in Restore & log and name it yourself. It takes under a minute and gives you something to return to whatever else happens.

## Undoing automatic fixes

Fixes the scan applies show under **Fixed automatically** in the results, with the old and new value and an **Undo** (and **Undo all** after a "Fix and tell me after" scan). Undoing one puts it on **Settings Lathe leaves alone**, so it is not applied again by itself. See [Full scan](scan.md#automatic-fixes-next-release-not-in-085).

## What undo can't do

- Reverting a log line puts back that one value. It does not undo other things that depend on it (for example, a driver you installed afterwards).
- A restore point rolls back system settings and drivers, not your files (and it removes programs installed after it), and Windows deletes old restore points when it needs the disk space.
- BIOS settings (Resizable BAR, Curve Optimizer and similar) are not changed by Lathe. It gives you the steps, and undoing them is done in the BIOS.

## What is preview

The restore-point creation, the log revert and the system restore have been exercised in tests and on development machines. Run through them yourself on a PC you can afford to restore before you rely on them.

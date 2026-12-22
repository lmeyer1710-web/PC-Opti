<!-- Needs PR #43 (Timeline tab) merged; the backend is already on main (#39, #44). -->
# What changed since it was fine?

When something breaks, the useful question is "what is different since it worked?". **Restore & log > Timeline** answers it from the history Lathe keeps of your PC.

## Where the history comes from

Each time you run a health check or scan, Lathe saves a snapshot of the things that usually matter: the Windows version and updates, the BIOS version, the graphics and Wi-Fi driver versions, and the settings Lathe itself changed. Comparing two snapshots shows what differs. The snapshots stay on your PC.

A tab with no snapshots says "Nothing recorded yet. Changes show up here after your next health check." Run a health check and come back.

## Since it was fine

1. Open **Restore & log > Timeline**.
2. Under **Since it was fine**, pick the past scan from when everything worked and press **This was fine**.
3. Lathe lists what changed after it: a Windows update, a BIOS or driver change, or a setting Lathe changed or put back.
4. **Clear** forgets the mark.

If nothing changed since then, it says so. That is also useful: it points away from software changes.

## Reading the list

Each row has a type (Windows, BIOS, Graphics driver, Wi-Fi driver, Lathe change, Lathe put back), what happened, and the details such as "NVIDIA 551.23 to 552.44".

- **"Around" and "Found between two scans":** when Lathe learned of a change by comparing two scans, it knows it happened between them, not when exactly. These rows are marked and are not exact times.
- A change that comes right before a problem is a lead, not proof.

## Settings Lathe changed that no longer hold

Windows updates and other software sometimes reset a setting. This list shows each setting Lathe set that is now different, what it was set to, what it is now, and (when known) the Windows change that came after. **Reapply** opens the normal change dialog, so nothing is set again silently, and each change is logged and can be reverted.

## Everything that changed

The full list, newest first, not only the part since the marked scan.

## What is preview

Rows come from what the scan can read. A change it can't read won't show. The comparison has been tested on made-up snapshots, not on a long history from real PCs. In the browser preview the screen shows sample data and is labelled "Sample data, not from this PC".

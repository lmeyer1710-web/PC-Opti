# How to refresh the known-issue list and the other dated facts

For whoever maintains Lathe's dated data. Nothing here is automatic: Lathe never fetches these at run time, and an entry that is not refreshed stops being shown as current on its own (it says "may be out of date"). Refreshing means a person reads a source, edits one file, and opens a draft pull request.

## What is dated, and where it lives

| What | Where | Trusted until |
| --- | --- | --- |
| Known issues other people reported (a build, driver or setting) | `crates/pcopti-core/assets/known-issues.json` (lands with the known-issues report PR), format in `known-issues-format.md` | each entry's `expires` |
| Windows support end dates (the Windows 10 card) | `ENTRIES` in `crates/pcopti-core/src/scan/win_support.rs` | each entry's `expires` |
| Microsoft figures used by rules: 11 GB free for updates, event ids 20 and 37 | the rule's doc comment in `scan/rules.rs` and its row in `docs/events.md` | when Microsoft's page changes; recheck at each refresh |
| Rule advice links (Microsoft Learn or Support pages) | `scan/advice.rs` (lands with the rule-advice PR) | recheck at each refresh |

## Refresh checklist (do it at least every three months, and sooner when a Windows or driver problem is in the news)

1. **List what is about to expire.** Open each file above and note every entry whose `expires` falls in the next 30 days, plus any already past.
2. **Open each entry's source.** The page must still exist and still say what the entry says. A page that moved, was deleted or changed: update the entry or remove it. Do not keep an entry whose source you could not open.
3. **Check for a fix.** If the source or the maker now lists a fixed version, add `fixedIn` and `fixedFact` so PCs at or above it no longer match, or remove the entry.
4. **Re-read the number or date.** For support dates, read the Microsoft Lifecycle page. For free space, read "Free up space for Windows updates" on support.microsoft.com. For event ids, read the Microsoft Learn page named in `docs/events.md`. Copy the exact words into the doc comment or entry, with the date you read it.
5. **Set the new dates.** `checkedOn` (or `checked_on`) is today. `expires` is at most six months ahead for support dates and at most three for known issues. A test refuses an expiry before the check date or support dates trusted for more than about six months.
6. **Add new entries only with a primary source.** A Microsoft, driver-maker or PC-maker page, release note or support article, with its date. No forum threads and no Microsoft Q&A questions as sources. If there is no primary source, do not add the entry; write the idea down in the pull request instead.
7. **Word it as "reported".** Say what was reported and for which versions, in plain words. No "is broken", no speed or frame-rate promises, no commands for the person to type. Advice is steps the person does; Lathe changes nothing.
8. **Run the checks.** `cd crates/pcopti-core && cargo test` (the list is parsed and every entry's source, date and expiry are checked), then `cargo test` in `crates/pcopti-win`, and `cargo check --target x86_64-pc-windows-gnu` in `src-tauri`.
9. **Open a small draft pull request** that says which entries were rechecked, which were changed, removed or added, and the source and date for each. A tester checks that each link opens; the lead merges.
10. **Signed list (once the key exists).** A refreshed list that is offered as a download needs a detached signature made with the release key (release engineer). Until a public key is built into the app, downloaded lists are not accepted and the list shipped with the app is the only one used.

## What a refresh must never do

- Show an old date as current: if you cannot recheck it, let it expire.
- Add a source you did not open yourself.
- Put a user's name, a network name or a path in an entry.
- Turn "reported" into a statement of fact.

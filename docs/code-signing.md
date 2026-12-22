# Code signing plan (SignPath Foundation)

Goal: Windows SmartScreen stops saying "Windows protected your PC" for Lathe installers. Free for open source through the
[SignPath Foundation](https://signpath.org). Terms read on 2026-12-22 from <https://signpath.org/terms>; acceptance is at SignPath's discretion.
Note: a new certificate still needs reputation, so expect the warning to fade over weeks, not at once.

## Eligibility check against the terms

| Requirement | State |
|---|---|
| OSI license, no dual licensing | MIT `LICENSE` exists. OK |
| No proprietary components | Needs a check of bundled parts: LibreHardwareMonitor (MPL-2.0) and the PawnIO driver download are third party and not built here; confirm both are fine as "not our binaries" or are not inside the signed installer. **Open** |
| Actively maintained, version already released | Yes (v0.8.5 released) |
| Functionality documented on the download page | README only; add a short feature list to the release page. **Open** |
| Own binaries, verifiable automated build | Release workflow builds from source on GitHub runners. Needs the build to run from a tag and use SignPath's GitHub trusted build system. **Open** |
| Manual approval of each release | Built into SignPath (approver clicks). Louis, or a person he names |
| No hacking tools | Not applicable: the scanner reads and reports |
| User privacy: describe any data sent | The app talks to GitHub (updates) and, only when the user turns it on, the Claude API for the AI step. Needs a written privacy statement and, per the terms, shown during install with a way to switch it off. **Open** |
| System changes only with clear warnings | Tweaks are opt-in with an Apply bar and revert. Keep that wording in the policy |
| Matching uninstall | NSIS/MSI uninstallers exist; the fan service uninstall hook is in PR #35. **Open until #35 merges** |
| MFA on SignPath and GitHub for all team members | Louis must confirm 2FA on both |
| Roles: authors, reviewers, approvers | Louis is all three today; write that down |
| "Code signing policy" section on the home/download page | Add to README (text below) |
| Product name and version set in every build | `tauri.conf.json` has both; the installer product name is still PC-Opti, rename is tracked separately |

## What Louis needs to do (cannot be done by Claude)
1. Apply at <https://signpath.org/apply> with the repository link, and confirm 2FA is on for GitHub and the SignPath account.
2. Name the approver(s) for signing requests.
3. After approval: create the SignPath organization/project, then store the API token as the repository secret `SIGNPATH_API_TOKEN` and the IDs as repository variables (`SIGNPATH_ORGANIZATION_ID`, project and policy slugs).

## README text to add ("Code signing policy")
> Free code signing for Windows installers is provided by [SignPath.io](https://signpath.org), certificate by the SignPath Foundation.
> Roles: committers and reviewers: Louis (project owner); approver: Louis.
> Privacy: Lathe works on your PC. It contacts GitHub to check for updates. It contacts the Claude API only if you switch the AI step on, and then sends the scan facts shown in the preview. It sends no crash dumps and no network names.
(Louis to confirm the privacy text matches what the AI step really sends before it is published.)

## Workflow stub (not active; add after SignPath approves the project)
The signing job takes the unsigned installers from the build, asks SignPath to sign them, then uploads the signed files to the release. The signature for the updater (`docs/signed-updates.md`) is made from the **signed** installer, so it must run after this job.

```yaml
  sign:
    needs: windows            # a job that uploads unsigned installers with actions/upload-artifact first
    runs-on: windows-latest
    permissions: { contents: read, actions: read }
    steps:
      - uses: actions/download-artifact@v4   # pin by SHA when added
        with: { name: unsigned-installers, path: unsigned }
      - id: upload
        uses: actions/upload-artifact@v4     # SignPath reads the artifact from this run
        with: { name: signpath-input, path: unsigned/*-setup.exe }
      - uses: signpath/github-action-submit-signing-request@v1   # pin by SHA when added
        with:
          api-token: ${{ secrets.SIGNPATH_API_TOKEN }}
          organization-id: ${{ vars.SIGNPATH_ORGANIZATION_ID }}
          project-slug: lathe
          signing-policy-slug: release-signing
          github-artifact-id: ${{ steps.upload.outputs.artifact-id }}
          wait-for-completion: true
          output-artifact-directory: signed
```
The MSI would need its own artifact configuration in SignPath. Details vary by SignPath version; check <https://docs.signpath.io/trusted-build-systems/github> when the account exists.

## Limits
Nothing here was tried against a real SignPath account. Eligibility is my reading of the terms, not SignPath's decision.

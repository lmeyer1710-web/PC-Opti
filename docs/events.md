# Event IDs the rules read

Every Windows event the scan rules use: what it means, where the meaning comes from, and which fixture covers it.
The rules never match on the number alone: provider, ID and log are all checked (the collector does that).

How to read the **Source** column:
- **Microsoft page**: a Microsoft page that names this event (link). Pages are as recorded in `research.md` on 2026-12-22; Dex did not re-read each one.
- **Manifest [M1]**: only the event manifest dumped by a third-party project ([EVTX-ETW-Resources](https://github.com/nasbench/EVTX-ETW-Resources), Windows 11 24H2 build 26100). Not a Microsoft page.
- **Event text**: the message Windows itself logs, seen in user posts on Microsoft Q&A. Not Microsoft documentation.
- **Unsourced**: no page was found. The rule still reads it, and the wording on screen stays careful.

Nothing here has been checked on a real PC yet. A fixture shows the rule's logic on invented data; it does not prove the event looks that way on a real machine.

| Fact id | Event (log, provider, ID) | Meaning | Read by rule | Source | Fixture |
|---|---|---|---|---|---|
| `crash.unclean_restart` | System, Microsoft-Windows-Kernel-Power, 41 | The PC restarted without a clean shutdown. `BugcheckCode` non-zero means a blue screen; both `BugcheckCode` and `PowerButtonTimestamp` zero means no crash record and no power-button press | `crash.bugcheck`, `crash.power-loss`, `crash.freeze` | Manifest [M1]. No Microsoft page recorded. **Unsourced** as a page | `tests/fixtures/rules/crash.power-loss/fires.json`, `tests/fixtures/rules/crash.freeze/fires.json`, `tests/fixtures/rules/crash.bugcheck/fires.json` |
| `crash.bugcheck` | System, Microsoft-Windows-WER-SystemErrorReporting, 1001 | Windows recorded a blue screen at the next start | `crash.bugcheck`, `self.tweak-suspect` | Manifest [M1]. **Unsourced** as a page. 1001 is also used by Windows Error Reporting in the Application log, so the log is part of the match | `tests/fixtures/rules/crash.bugcheck/fires.json` |
| `crash.dump_setup_failed` | System, volmgr, 46 | Crash dump setup failed; the next crash may leave no dump. Can be ignored during a clean install | `crash.no-evidence` | [Microsoft page: Event 46](https://learn.microsoft.com/en-us/troubleshoot/windows-server/performance/event-id-46-start-a-computer) | `tests/fixtures/rules/crash.no-evidence/fires.json` |
| `hw.whea#17` | System, Microsoft-Windows-WHEA-Logger, 17 | A corrected PCIe hardware error | `hw.whea-corrected` | Manifest [M1] and event text. **Unsourced** as a Microsoft page (WHEA docs do not list IDs; checked in PR #184) | `tests/fixtures/rules/hw.whea-corrected/fires.json` |
| `hw.whea#19` | same, 19 | "A corrected hardware error has occurred" (processor core) | `hw.whea-corrected` | Event text. **Unsourced** as a Microsoft page | `tests/fixtures/rules/hw.whea-corrected/fires-mixed-ids.json` |
| `hw.whea#47` | same, 47 | "A corrected hardware error has occurred" (memory) | `hw.whea-corrected` | Event text. **Unsourced** as a Microsoft page | `tests/fixtures/rules/hw.whea-corrected/fires-mixed-ids.json` |
| `hw.whea#18` | same, 18 | A fatal processor hardware error | `hw.whea-fatal` | Manifest [M1]. **Unsourced** as a page | `tests/fixtures/rules/hw.whea-fatal/fires.json` |
| `hw.whea#20` | same, 20 | A fatal hardware error (AMD northbridge, per the manifest) | `hw.whea-fatal` | Manifest [M1]. **Unsourced** as a page | `tests/fixtures/rules/hw.whea-fatal/fires-20.json` |
| `hw.whea#46` | same, 46 | A fatal memory error (per the manifest) | `hw.whea-fatal` | Manifest [M1]. **Unsourced** as a page | `tests/fixtures/rules/hw.whea-fatal/fires-46.json` |
| `gpu.timeout` | System, Display, 4101 | The display driver stopped responding and recovered (TDR) | `gpu.hang` | [Microsoft archive page: Event 4101](https://learn.microsoft.com/en-us/archive/technet-wiki/1462.event-id-4101-display-driver-timeout-detection-and-recovery) | `tests/fixtures/rules/gpu.hang/fires.json` |
| `disk.event#153` | System, disk, 153 | A disk I/O was retried | `disk.errors` | [Microsoft archive page: Interpreting event 153](https://learn.microsoft.com/nl-nl/archive/blogs/ntdebugging/interpreting-event-153-errors). 153 is also an NVIDIA event, so the provider is part of the match | `tests/fixtures/rules/disk.errors/fires.json` |
| `cpu.firmware_limited` | System, Microsoft-Windows-Kernel-Processor-Power, 37 | The speed of processor x in group y is being limited by system firmware | `cpu.firmware-limited` | [Microsoft Learn: Kernel processor power Event ID 37](https://learn.microsoft.com/en-us/troubleshoot/windows-server/setup-upgrade-and-drivers/event-id-37-windows-kernel-processor-power) (page updated 2026-02-12; it is written for Windows Server 2016, the event text matches the client one but that is not stated by Microsoft). Shown only when 3 or more in 7 days, as info | inline test in `src/scan/tests.rs` |
| `update.install_failed` | System, Microsoft-Windows-WindowsUpdateClient, 20 | Installation failure: Windows failed to install the following update with error %1: %2 | `update.repeated-failure` | [Microsoft Learn archive: Event ID 20 - WUA Update Installation](https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2008-r2-and-2008/cc735642(v=ws.10)) (Windows Server 2008 page, last updated 2010-02-02; the only Microsoft page found, and it does not say current Windows still logs it). Shown only when 3 or more in 14 days, at info level only until a real scan shows event 20 on a current PC | inline test in `src/scan/tests.rs` |
| `wifi.disconnected` | Microsoft-Windows-WLAN-AutoConfig/Operational, WLAN-AutoConfig, 8003 | Disconnected from a Wi-Fi network, with a `ReasonCode` | `wifi.driver-drops`, `wifi.after-sleep`, `wifi.power-saving`, `wifi.new-driver` | [Microsoft page: Event 8002](https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2008-r2-and-2008/cc735927(v=ws.10)) covers the sibling 8002 only; 8003 from Manifest [M1]. **Unsourced** as its own page. Reason codes: [WLAN_REASON_CODE](https://learn.microsoft.com/en-us/windows/win32/nativewifi/wlan-reason-code) | `tests/fixtures/rules/wifi.driver-drops/fires.json` |
| `wifi.adapter_reset` | System, Microsoft-Windows-NDIS, 10400 | The network adapter is resetting | `wifi.driver-drops` | Manifest [M1]. **Unsourced** as a page. Provisional in the fixtures | `tests/fixtures/rules/wifi.driver-drops/fires.json` |
| `wifi.driver_installed` | Microsoft-Windows-Kernel-PnP/Configuration, Kernel-PnP, 400 | A driver was configured (version, date, provider) | `wifi.driver-drops`, `wifi.new-driver` | Manifest [M1]. **Unsourced** as a page | `tests/fixtures/rules/wifi.new-driver/fires.json` |
| `power.resume` | System, Microsoft-Windows-Kernel-Power, 107 | The PC woke from sleep | `wifi.after-sleep` | Manifest [M1]. **Unsourced** as a page | `tests/fixtures/rules/wifi.after-sleep/fires.json` |
| `boot.time` | Microsoft-Windows-Diagnostics-Performance/Operational, 100 | How long a startup took (`BootTime`, milliseconds) | `boot.slower` | **Unsourced**: not in `research.md`. The rule uses the number as a trend only, never as a verdict on one boot | `tests/fixtures/rules/boot.slower/fires.json` |

## Collected but not read by any rule
These events are collected for the timeline, the crash views or the support report. No rule judges them (see the INFO_ONLY list in the coverage test once it lands).

| Fact id | Event | Source |
|---|---|---|
| `crash.suspected_driver` | WER-SystemErrorReporting 1019 | Manifest [M1] |
| `crash.dump_problem` | WER-SystemErrorReporting 1000, 1006, 1018 | Manifest [M1] |
| `crash.dump_write_failed` | volmgr 161 | User post only; **unsourced** |
| `hw.thermal_shutdown` | Kernel-Power 86 | Manifest [M1] |
| `crash.unexpected_shutdown` | EventLog 6008 | [Microsoft blog archive](https://learn.microsoft.com/en-us/archive/blogs/yongrhee/how-to-troubleshoot-an-event-id-6008-the-previous-system-shutdown-at-time-on-date-was-unexpected) |
| `crash.planned_shutdown` | User32 1074 | Manifest [M1] |
| `app.crash`, `app.hang` | Application Error 1000, Application Hang 1002 | **Unsourced** here |
| `disk.event#129` | disk 129 | **Unsourced** here |
| `wifi.connected`, `wifi.connect_failed`, `wifi.security_event#*` | WLAN-AutoConfig 8001, 8002, 11002/11004/11005/11006 | 8002: Microsoft page above; the rest Manifest [M1] |
| `wifi.limited_connectivity` | WLAN-AutoConfig 4003 (System log) | Manifest [M1] |
| `power.wake`, `power.sleep`, `power.standby_enter`, `power.standby_exit` | Power-Troubleshooter 1; Kernel-Power 42, 506, 507 | Manifest [M1] |
| `net.dhcp_problem`, `net.dns_timeout` | Dhcp-Client 1001-1003; DNS-Client 1014 | Manifest [M1] |
| `mem.low_virtual` | System, Microsoft-Windows-Resource-Exhaustion-Detector, 2004 | Windows successfully diagnosed a low virtual memory condition | `memory.low-virtual`, `memory.low-virtual-repeated` | [Microsoft Learn: Event ID 2004, Resource Exhaustion Detector](https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-server-2008-r2-and-2008/cc774731(v=ws.10)) (archived Windows Server 2008 page; the client event text matches but Microsoft does not say so). 1-2 in 30 days is info, 3 or more is a warning; the process list in the event is never read | inline test in `src/scan/tests.rs` |

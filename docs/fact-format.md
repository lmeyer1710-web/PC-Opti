# Fact file format, version 1 (revised 22 Dec, collector 1.0.0)

What the collector writes, and what the rules, tests and screens read. One scan is one JSON file, UTF-8 without a byte order mark.
It follows the `Fact` shape in section 10 of `holistic-pc-scanner.md`. Differences from that section are listed at the end.

## The file

```json
{
  "format": "pcopti.facts",
  "version": 1,
  "synthetic": false,
  "scan": {
    "startedAt": "2026-12-22T01:40:00Z",
    "finishedAt": "2026-12-22T01:40:09Z",
    "windowDays": 30,
    "utcOffsetMinutes": -300,
    "elevated": true,
    "collectorVersion": "1.0.0"
  },
  "collectors": [
    { "id": "crash.events", "state": "ok", "ms": 840, "note": null, "owns": ["crash.unclean_restart", "hw.whea#*"] }
  ],
  "facts": [],
  "aliases": { "network-1": "HomeWifi" }
}
```

| Field | Meaning |
|---|---|
| `synthetic` | `true` in every invented test file. The collector always writes `false` |
| `scan.windowDays` | How far back events were read |
| `scan.utcOffsetMinutes` | The PC's offset at scan time, for showing local times |
| `collectors` | One entry per collector, including those that failed. `state` is `ok`, `timeout` or `error`. `owns` lists the facts it should write (a trailing `*` matches the rest of the name). **If a collector is not `ok`, every fact it owns that is missing was not checked** |
| `aliases` | Always `{}` in this file. The real names behind `network-N` and `adapter-N` are in a second file, `<name>.aliases.json`, **for the screen on this PC only and never shared**. Everything in the facts file already uses the alias. When the facts go to the screen instead of a file, no alias file is written |

All times are UTC, `YYYY-MM-DDTHH:MM:SSZ`.

## A fact

```json
{
  "id": "wifi.adapter.driver_version#adapter-1",
  "value": "23.60.1.2",
  "state": "ok",
  "source": "cim:MSFT_NetAdapter",
  "readAt": "2026-12-22T01:40:03Z",
  "observedAt": null,
  "privacy": "send",
  "policy": null,
  "note": null
}
```

| Field | Rule |
|---|---|
| `id` | Unique in the file. The part before `#` is the **kind**, which rules match on. The part after `#` names the instance, when there can be several |
| `value` | String, whole number, true/false, list of strings, or an event group (below). Always `null` unless `state` is `ok` |
| `state` | See the next table |
| `source` | `event:<provider>/<id>`, `reg:<path>\<name>`, `cim:<class>`, `file:<folder>` or `api:<name>` |
| `readAt` | When the collector read it. Automatic fixes must check this is from the scan they act on |
| `observedAt` | When the thing happened, if it has one time. Otherwise `null` |
| `policy` | `"none"`: checked, no organisation policy sets it. `"set"`: a policy sets it, so it must not be changed. `null`: **not checked, treat as possibly controlled**. See "Managed PCs" |
| `privacy` | `send`, `replace` or `local_only`. A missing or unknown value must be read as `local_only` |
| `note` | Short fixed code explaining the state, such as `channel_disabled`. Never free text from Windows |

| State | Meaning | How to treat it |
|---|---|---|
| `ok` | Read. A count of 0 is a real 0 | Use it |
| `not_set` | The setting does not exist, so Windows uses its default | Use it as "default" |
| `denied` | Windows refused the read | **Not checked** |
| `unsupported` | This PC or Windows version does not have it | **Not checked** |
| `timeout` | Took too long | **Not checked** |
| `error` | Failed for another reason | **Not checked** |

A rule may only say "passed" when every fact it needs is `ok` or `not_set`. If a collector timed out, its facts are missing, so a **missing fact also means not checked**.

`replace` means the value holds aliases instead of the real names, so it can be sent as it is.

## An event group

All events with one provider and ID become one fact.

```json
{
  "id": "wifi.disconnected",
  "value": {
    "count": 14,
    "truncated": false,
    "first": "2026-12-09T19:12:44Z",
    "last": "2026-12-21T22:05:10Z",
    "records": [
      { "at": "2026-12-21T22:05:10Z", "eventId": 8003,
        "data": { "InterfaceGuid": "adapter-1", "SSID": "network-1", "ReasonCode": "229387" } }
    ]
  },
  "state": "ok",
  "source": "event:Microsoft-Windows-WLAN-AutoConfig/8003",
  "observedAt": "2026-12-21T22:05:10Z",
  "privacy": "replace",
  "note": null
}
```

- `read` is how many events matched the provider and ID before the field filter ran, and `count` is how many were kept. **`read` above 0 with `count` 0 means the filter rejected everything, probably a wrong field name, so a rule must not treat it as "no events".** Today this can only happen for `wifi.driver_installed` and `wifi.adapter_reset`, and for the intended exclusion of other interfaces.
- `records` is newest first and holds up to 500. `truncated` is `true` when more exist; `count` then stops at 5,000 and means "at least".
- `data` values are always strings, copied from the event as they are. Only fields on the collector's allowlist appear. **A field can be missing**, so rules must handle that.
- To cite one record, use `<fact id>@<position>`, counting from 0: `wifi.disconnected@0`.
- Rules get all the records. Cutting them to a count and a few samples happens just before sending to Claude, not here, because rules such as `wifi.after-sleep` need every time.

### Times that are easy to misread

Event 41, 1001 and 6008 are written at the **next start**, not at the crash. The crash was earlier, possibly by days. For 6008 the collector adds `StoppedAt` to `data` when the event holds a believable time. Otherwise treat the time as "crashed some time before this".

### Managed PCs

Only the power plan facts carry a real `policy` today. For everything else `policy` is `null`, because there is no single place Windows keeps this. An automatic fix must therefore also require `sys.domain_joined` to be `false` and `sys.mdm_enrollments` to be `0`, both `ok`. If either is true or not checked, ask instead of fixing.

## Facts in version 1

### System and log coverage

| Kind | Value |
|---|---|
| `sys.windows.build` | `"26200.7309"` |
| `sys.windows.display_version` | `"25H2"` |
| `sys.windows.edition` | `"Core"` (Home), `"Professional"`, `"Enterprise"`. The EditionID, never the display name. Not in REQUIRED. |
| `sys.machine.manufacturer`, `sys.machine.model` | String |
| `sys.bios.version`, `sys.bios.date` | String, `YYYY-MM-DD` |
| `sys.cpu.name` | String |
| `sys.gpu.name#gpu-N`, `sys.gpu.driver_version#gpu-N` | String |
| `sys.gpu.driver_date#gpu-N` | UTC time Windows records as the installed graphics driver's build date (Win32_VideoController.DriverDate). Rule `gpu.driver-old` |
| `sys.has_battery` | true/false. A rough laptop test |
| `sys.secure_boot` | 1 = on, 0 = off (registry UEFISecureBootEnabled, no admin). `not_set` = legacy BIOS mode, not "off". Rule `game.anticheat` |
| `sys.tpm.present` | true/false from Win32_Tpm. Denied without admin. A TPM turned off in the BIOS reads as false |
| `sys.tpm.version` | String such as `2.0`, only when a TPM is present |
| `defender.exclusions` | Windows Security exclusion folders from Get-MpPreference: `count` and the last two parts of any game library folder (`game_folders`, at most 20). Never the full path. Local only; reading it needs admin on some PCs (`needs_admin`). Rule `defender.game-exclusions` |
| `ram.total_bytes`, `ram.module_count` | Installed memory from Win32_PhysicalMemory (Capacity summed, modules counted). Context only |
| `ram.configured_mts`, `ram.rated_mts` | The speed memory runs at (lowest ConfiguredClockSpeed) and the speed the modules report (lowest Speed), in MT/s. Blank or 0 is `not_set`, never 0. Rule `ram.speed-below-rated` (information only) fires when running is a tenth or more below reported. The reported speed may only be the standard one |
| `display.count`, `display.width#display-N`, `display.height#display-N`, `display.refresh_millihz#display-N`, `display.max_refresh_millihz#display-N`, `display.hdr#display-N` | Active monitors from the display-config API (added to the file by Rust, not PowerShell): desktop size, refresh in thousandths of a hertz (blank is `not_set`, never 0), and the highest refresh Windows lists for that monitor at its current size (`EnumDisplaySettings`, without raw modes; blank is `not_set`). Rule `display.refresh-below-max` compares the two in whole hertz, HDR `on`/`off` (`unsupported` when the monitor or driver offers none). Numbers only: no monitor name, maker code or serial reaches a fact; the raw EDID is for the local screen only |
| `disk.health#disk-N` | `Healthy`, `Warning` or `Unhealthy` (Get-PhysicalDisk). Rule `disk.health`. Drives numbered, no names |
| `disk.wear#disk-N` | Percentage of rated endurance used (Get-StorageReliabilityCounter, usually needs admin). 90 or more fires |
| `disk.media_errors#disk-N` | Uncorrected read plus write errors; above 0 fires. Same admin note |
| `disk.latency_max_ms#disk-N` | Longest single read or write request in ms (Get-StorageReliabilityCounter); over 10000 fires (Microsoft's own 10 s note). Blank is `not_set`, never 0 |
| `disk.temp#disk-N`, `disk.power_on_hours#disk-N`, `disk.errors_corrected#disk-N` | Context only, never fire. Blank is `not_set`. This is the Windows summary, not full SMART |
| `sys.domain_joined` | true/false |
| `sys.mdm_enrollments` | Number of device-management enrolments (Intune and similar) found |
| `sys.boot_time` | Time |
| `log.oldest#system`, `#application`, `#wlan`, `#pnp`, `#dhcp` | Time of the oldest event left. If it is later than the start of the window, "no events" proves less. `unsupported` with note `channel_disabled` for a switched-off log; `not_set` with `log_empty` for an empty one |

### Crashes (section 4.1)

| Kind | Source | `data` fields |
|---|---|---|
| `crash.unclean_restart` | Kernel-Power 41 | `BugcheckCode` (decimal), `BugcheckParameter1` to `4`, `PowerButtonTimestamp`, `SleepInProgress` |
| `crash.bugcheck` | WER-SystemErrorReporting 1001 | `StopCode` (hex), `Parameters`, `DumpFile` (name only) |
| `crash.unexpected_shutdown` | EventLog 6008 | none. Its fields are unnamed and translated, so only the event's own time is used (written at the next start) |
| `crash.planned_shutdown` | User32 1074 | `Process` (name only), `ReasonCode` |
| `crash.suspected_driver` | WER-SystemErrorReporting 1019 | `SuspectedDriver` (file name). Windows' own lead, not proof |
| `crash.dump_problem` | WER-SystemErrorReporting 1000, 1006, 1018 | none; use `eventId`. No dump saved or dump deleted for lack of space |
| `hw.thermal_shutdown` | Kernel-Power 86 | none |
| `cpu.firmware_limited` | Kernel-Processor-Power 37 (firmware limited the processor below its rated speed); count and times only. Rule `cpu.firmware-limited` |
| `mem.low_virtual` | Resource-Exhaustion-Detector 2004 (low virtual memory); the event group holds count and times only. Rules `memory.low-virtual` and `memory.low-virtual-repeated` |
| `crash.dump_setup_failed` | volmgr 46 | none |
| `crash.dump_write_failed` | volmgr 161 | none |
| `hw.whea#17`, `#18`, `#19`, `#20`, `#46`, `#47` | WHEA-Logger. 18, 20 and 46 are fatal | `ErrorSource`, `ErrorType`, `ApicId`, `MCABank`, `MciStat`, `PrimaryDeviceName` |
| `gpu.timeout` | Display 4101 | `Driver` |
| `gpu.driver_event#nvidia`, `#amd` | `nvlddmkm`, `amdwddmg` | none; use `eventId`. All events of that provider; the channel and AMD's provider name are unconfirmed |
| `disk.event#153`, `#129` | disk | none. A few retries are normal |
| `app.crash` | Application Error 1000 | `App`, `Module`, `ExceptionCode` |
| `app.hang` | Application Hang 1002 | `App` |
| `crash.dump#N` | Dump file header | A list: `["file=122126-9000-01.dmp", "stop=0x0000009f", "p1=0x3", "p2=...", "p3=...", "p4=...", "uptime_s=5400"]`. `observedAt` is the crash time |
| `crash.dump_count`, `crash.full_dump_present` | `C:\Windows` | Number, true/false |
| `gpu.live_report_count` | `C:\Windows\LiveKernelReports` | Number in the window |
| `crash.config.dump_type`, `.auto_reboot`, `.overwrite` | `CrashControl` | Number |
| `gpu.config.tdr_level`, `gpu.config.tdr_delay` | `GraphicsDrivers` | Number, or `not_set` (the normal state) |
| `driver.verifier.drivers` | Memory Management `VerifyDrivers` | List of driver names (`["*"]` means all), or `not_set` |
| `crash.config.page_files` | Memory Management `PagingFiles` | List. Empty means the page file is off |

### Wi-Fi (section 4.2)

| Kind | Source | Value or `data` fields |
|---|---|---|
| `wifi.adapter_count` | MSFT_NetAdapter | Number. 0 means there is no Wi-Fi adapter. Virtual adapters such as Wi-Fi Direct are not counted |
| `wifi.adapter.model#A`, `.driver_version#A`, `.driver_date#A`, `.driver_provider#A` | MSFT_NetAdapter | String. `A` is `adapter-1` and so on |
| `wifi.adapter.power_off_allowed#A` | Get-NetAdapterPowerManagement | `Enabled`, `Disabled` or `Unsupported` |
| `wifi.adapter.pnp_capabilities#A` | Adapter's registry key | Number |
| `wifi.adapter.setting#A/<keyword>` | Get-NetAdapterAdvancedProperty | List: `["value=2", "default=0"]`. `default` is missing if the driver gives none. `send` only for standardized `*` keywords and a short list of known roaming, band and power names; any other keyword is `local_only` |
| `wifi.adapter.filters#A` | Get-NetAdapterBinding | List of enabled components not named `ms_*`. `local_only`, since it can name a company's VPN or security product |
| `wifi.power_plan_saving#ac`, `#dc` | Active power plan | Number: 0 is maximum performance, 3 is maximum saving |
| `wifi.connected` | WLAN-AutoConfig 8001 | `InterfaceGuid`, `SSID`, `PHYType` |
| `wifi.connect_failed` | 8002 | `InterfaceGuid`, `SSID`, `ReasonCode`, `RSSI` |
| `wifi.disconnected` | 8003 | `InterfaceGuid`, `SSID`, `ReasonCode` |
| `wifi.security_event#11002`, `#11004`, `#11005`, `#11006` | WLAN-AutoConfig | `InterfaceGuid`, `SSID`, `ReasonCode`, `Dot11StatusCode`. 11002 is a failed association and 11006 a security failure. **11004 and 11005 are normal** |
| `wifi.excluded_other_interface` | Count of 8001 to 8003 and 1100x events dropped because they came from an interface that is not one of this PC's real Wi-Fi adapters (Wi-Fi Direct and so on). Without this the counts would not match Event Viewer |
| `wifi.limited_connectivity` | WLAN-AutoConfig 4003, **System** log | `InterfaceGuid` if present |
| `wifi.adapter_reset` | NDIS 10400 | `AdapterName` (the adapter's alias), `ResetReason`, `ResetCount` |
| `power.wake` | Power-Troubleshooter 1 | `SleepTime`, `WakeTime` |
| `wifi.driver_installed` | Kernel-PnP/Configuration 400, Wi-Fi adapters only | `Adapter`, `DriverVersion`, `DriverDate` |
| `power.sleep`, `power.resume` | Kernel-Power 42, 107 | none |
| `power.standby_enter`, `power.standby_exit` | Kernel-Power 506, 507 | none |
| `net.dhcp_problem` | Dhcp-Client 1001, 1002, 1003 | none; use `eventId` |
| `net.dns_timeout` | DNS-Client 1014 | none. The site name is dropped |
| `net.virtual_adapters` | MSFT_NetAdapter | List of descriptions, for VPNs and network filters. `local_only` |
| `svc.start#WlanSvc`, `#Dhcp`, `#Dnscache`, `#NlaSvc` | Services registry key | Number: 2 automatic, 3 on demand, 4 disabled |

**Reason codes** stay numbers. The app turns them into text with `WlanReasonCodeToString`. Values used by rules, from Microsoft's Windows SDK metadata:

| Code | Name |
|---|---|
| 229378 | Driver disconnected while associating |
| 229387 | Driver disconnected |
| 229388 | Driver failed an operation |
| 229391 | Timed out waiting for the driver to disconnect |

A driver-reported disconnect does not prove the driver is at fault: a lost signal can be reported the same way.

**User-requested disconnects.** A disconnect the user asked for is also written as 8003. Its `ReasonCode` is not confirmed yet, so the collector does not filter it. Rules must not count every 8003 as a drop until it is known.

## Not collected yet

`boot.option#testsigning` and other boot options (reading them without the translated `bcdedit` output needs native code), `journal.change` (written by PC-Opti itself, not the collector), device-driver installs other than Wi-Fi (`dev.driver_installed#...`), and service start type changes (SCM 7040). A rule that needs a fact that is missing must report "not checked".

## What is never in the file

Windows user name, PC name, account IDs, IP and MAC addresses, serial numbers, website names, full file paths and translated event text. Wi-Fi names appear only in `aliases`.

## Not yet confirmed on a real PC

The names and layouts in `research.md` section 1 come from Windows' event manifests, not from a real scan. Still unconfirmed: the channel of `nvlddmkm`, `amdwddmg` as AMD's provider name, the field order of Display 4101, whether 1019 is written on ordinary PCs, the power-plan registry layout, the `MSFT_NetAdapter` property names on every driver, and the MDM enrolment check. A wrong name gives a missing field or a count of 0, not a crash. **So a count of 0 for these should not be trusted until one real scan is compared with Event Viewer.**

## Differences from section 10 of the plan

0. `readAt` and `policy` are new, for automatic fixes.
1. `aliases` is new. Names are replaced while collecting, not just before sending, so the rest of the file never holds them.
2. `note` is new, so the screen can say why something was not checked.
3. Events are grouped into one fact each, with records inside.
4. "Count, then sample" moves from collecting to sending.

## Names for the tester's provisional facts

`gpu.config.tdr_level`, `gpu.config.tdr_delay`, `driver.verifier.drivers`, `disk.event#153` and `wifi.adapter_reset` are used as you named them. `hw.whea#20` and `#46` too. The collector does not write `boot.option#testsigning` or `journal.change` yet.

## Watch-mode facts (names final, 22 December)

Written by Watch mode, never by the collector. Watch mode is not built, so a real scan does not hold them yet and nothing lists them as "not checked".

| Id | Value | Meaning |
|---|---|---|
| `watch.router_ok` | true/false | At the time of the latest Wi-Fi drop Watch mode logged, the default gateway answered a probe (true) or did not (false) |
| `watch.internet_ok` | true/false | At the same moment, a probe to a fixed outside address answered (true) or not (false) |

Both are `send`, `state` `ok`, with `readAt`. A rule that uses them (router or internet down while the adapter stays connected) is not written yet; it needs Watch mode to exist, and the tester's `wifi-router` fixture waits for it. Names are final, so the fixture can drop the word "provisional".

### GPU slowdown snapshot (collector `gpu.throttle`, rule `gpu.throttle`)

| Kind | Source | Value |
|---|---|---|
| `gpu.throttle#nvidia-N` | `nvidia-smi --query-gpu=clocks_event_reasons.*` (older drivers: `clocks_throttle_reasons.*`), read-only | List of the reasons active **at the moment of the scan**, from: `idle`, `power_cap`, `thermal_hw`, `thermal_sw`, `power_brake`, `app_clocks`. `[]` means none. `N` is the card's nvidia-smi index plus 1 (it does not match `gpu-N` from `sys.gpu.name`). `send` |

`unsupported` with note `no_nvidia_smi` (not an NVIDIA card or no driver tool), `unsupported` with `not_reported` (the card answered N/A), `error` with `query_failed`. All of those mean **not checked**. The rule fires only for `thermal_hw`, `thermal_sw` or `power_brake`; a power cap alone, idle clocks and the general `hw_slowdown` bit never count. One snapshot is weak evidence: the finding says so and suggests scanning again during a game. The fact is not in the required list, since most PCs without NVIDIA will never have it.

**Memory redaction:** the memory collector asks Windows only for Capacity, Speed and ConfiguredClockSpeed. Serial numbers, part numbers, manufacturers and slot names are never read, so they cannot reach a report or a request.

## Recurring errors (PR scanner/error-digest)

| Fact | Source | Notes |
|---|---|---|
| `errors.recurring` | System and Application logs, Level=2 (Error) | `local_only`. Value `{ read, truncated, groups: [{ log, source, eventId, count, days, first, last }] }`, up to 200 groups by count. `days` is the number of different UTC days with at least one event. No message text and no event data are read. Used only by the digest view (`scan::error_digest`), never by a rule. A state other than `ok` means "not checked", never "no errors". |

## Collector time budget (Dex, 2026-12-22)
`collect.ps1 -TotalBudgetSeconds` (default 150, 20 to 280) caps all collectors together; each also keeps its own `-CollectorTimeoutSeconds`. A collector that would start after the budget is used up is listed in `collectors` with `state: "skipped"` and `note: "total time budget used up"`; it never ran, so its facts are missing and shown as "not measured". `state` is now `ok`, `timeout`, `skipped` or `error`. The core reads `collectors` (field `FactFile.collectors`) and gives the reason when a missing fact belongs to a collector that did not finish ok.

## Cancelling a scan (Dex, 2026-12-22)
`collect.ps1 -CancelFile <path>`: when that file appears, the script stops within about 0.2 s, keeps every fact it has, lists the running collector and every collector that had not started as `state: "cancelled"`, and writes `scan.partial: true`. The app gives it 15 s to exit, then kills it (an error, no result). A partial scan is shown labelled partial, offers no fix, applies none, and is not remembered in history or as "scanned before".

## Facts added after the first list

These are collected today and are listed here so the docs-sync test (`tests/fact_docs.rs`) can hold the list true. The test fails if the collector writes a fact that is not named in this file, or if this file names a fact the collector does not write (except the short "planned" list in the test).

| Fact | What it holds |
|---|---|
| `boot.time` | Diagnostics-Performance 100 events: how long recent starts took. Rule `boot.slower` |
| `update.install_failed` | WindowsUpdateClient 20 events: failed update installs. Rule `update.repeated-failure` |
| `battery.design_capacity`, `battery.full_capacity` | Number (mWh), from BatteryStaticData and BatteryFullChargedCapacity. Not set on a desktop. Rule `battery.worn` |
| `disk.wear#disk-N`, `disk.temp#disk-N`, `disk.power_on_hours#disk-N`, `disk.media_errors#disk-N`, `disk.errors_corrected#disk-N`, `disk.latency_max_ms#disk-N` | Drive counters from MSFT_StorageReliabilityCounter and the disk event log; `not_set` when a drive does not report them. Rule `disk.health` |
| `disk.system_free_gb` | Whole GB free on the Windows drive. Rule `disk.system-low` |
| `crash.dump#N` | Header facts from a crash dump file (no file name, no content). `not_a_dump` when the file is not one |
| `crash.config.auto_reboot`, `crash.config.overwrite` | CrashControl numbers beside `crash.config.dump_type` |
| `svc.start#WlanSvc`, `#Dhcp`, `#Dnscache`, `#NlaSvc` | Service start type from the registry: 2 automatic, 3 manual, 4 disabled |
| `sys.gpu.driver_version#gpu-N` | Driver version string of each video controller |
| `startup.entry#N` | One start-up entry each: `{name, program, from, signature, publisher}`. `program` is the file name only (no folder); `signature` is `embedded`, `none` or `missing`, read from the file with no online check; `publisher` is the certificate common name. Local only; `#0` is `not_set` when there are none |
| `sys.documents_in_onedrive` | True when the Documents folder is kept in OneDrive (the shell-folder path contains OneDrive); only the yes or no is stored, never the path. Rule `saves.documents-onedrive` |
| `device.inventory` | `{gpu, monitors, audio, usb_controllers, drives, network}`: lists of device names as Windows reports them (serials, MAC addresses and instance ids are never read). Local only |
| `defender.exclusions` | `{count, game_folders}`: how many Defender exclusions exist and the last two path parts of those that cover game library folders (never a user name). `denied` with `needs_admin` without administrator rights. Local only. Rule `defender.game-exclusions` |
| `startup.entry#N` | One start-up entry each: `{name, program, from, signature, publisher}`. `program` is the file name only (no folder); `signature` is `embedded`, `none` or `missing`, read from the file with no online check; `publisher` is the certificate common name. Local only; `#0` is `not_set` when there are none |
| `reliability.records` | `{read, count, truncated, first, last, records}`: Reliability Monitor records, each `{at, eventId, data: {Source, Product}}`, text trimmed. Local only |
| `device.inventory` | `{gpu, monitors, audio, usb_controllers, drives, network}`: lists of device names as Windows reports them (serials, MAC addresses and instance ids are never read). Local only |
| `wifi.adapter.model#alias`, `wifi.adapter.driver_provider`, `wifi.adapter.driver_version`, `wifi.adapter.driver_date` | Wi-Fi adapter name and driver, by alias; the alias stays in memory only |
| `wifi.adapter.power_off_allowed#alias`, `wifi.adapter.pnp_capabilities`, `wifi.adapter.filters`, `wifi.adapter.setting#alias/keyword` | Wi-Fi power-saving settings and filter drivers. Local only except where marked |
| `defender.exclusions` | Windows Security exclusion folders from Get-MpPreference: `count` and the last two parts of any game library folder (`game_folders`, at most 20). Never the full path. Local only; reading it needs admin on some PCs (`needs_admin`). Rule `defender.game-exclusions` |

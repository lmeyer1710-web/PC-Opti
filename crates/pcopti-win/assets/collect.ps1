<#
PC-Opti fact collector: crashes and Wi-Fi. For Windows PowerShell 5.1.

READ-ONLY. It changes no setting, service, driver, log or registry value. The only thing it can
write is the one file named with -OutFile, and it refuses to replace a file that already exists.
It opens no network connection.

  powershell.exe -NoProfile -ExecutionPolicy Bypass -File collect.ps1 -OutFile C:\scan\facts.json

Without -OutFile the JSON goes to standard output and the real names are not written anywhere.
The facts file never holds real Wi-Fi names or adapter IDs; they go to a second file (-AliasFile),
which must not be shared. Run as administrator for a complete result;
without it, whatever Windows refuses is recorded as "denied".
Output format: fact-format.md, version 1.
#>
[CmdletBinding()]
param(
  [string]$OutFile,
  # Where the real Wi-Fi names and adapter IDs go. Default: next to -OutFile, named *.aliases.json.
  [string]$AliasFile,
  # At most 30 days: a longer window only costs time on a noisy PC and no rule looks back further.
  [ValidateRange(1, 30)][int]$Days = 30,
  [ValidateRange(5, 300)][int]$CollectorTimeoutSeconds = 45,
  # All collectors together. One that would start after this is skipped and listed as not measured.
  [ValidateRange(20, 280)][int]$TotalBudgetSeconds = 150,
  # If a file appears here, the scan stops cleanly: what was read is kept and the rest is marked cancelled.
  [string]$CancelFile
)

$ErrorActionPreference = 'Stop'
$CollectorVersion = '1.0.0'

# ---------------------------------------------------------------------------------------------
# Shared by every collector. Each one runs in its own runspace, so this is passed in as text.
# Set by the main part: $Sink (facts), $Shared (aliases, adapters), $Since and $Now (UTC), $WinDir
# ---------------------------------------------------------------------------------------------
$Common = {
  $ErrorActionPreference = 'Stop'
  $ProgressPreference = 'SilentlyContinue'
  $MaxRecords = 500
  $MaxCount = 5000
  # One event query may read for this long, then stops and says so. A noisy log cannot hold up the scan.
  $ReadBudgetSeconds = 10

  # ----- The only functions that touch Windows, besides the cmdlets and file reads in the collectors -----

  # Newest first. Uses the event reader directly: Get-WinEvent would build the translated message text.
  function Read-Events([string]$Log, [string]$XPath, [int]$Max, [bool]$OldestFirst, $Stopped = $null) {
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $query = New-Object System.Diagnostics.Eventing.Reader.EventLogQuery($Log, [System.Diagnostics.Eventing.Reader.PathType]::LogName, $XPath)
    $query.ReverseDirection = -not $OldestFirst
    $reader = New-Object System.Diagnostics.Eventing.Reader.EventLogReader($query)
    try {
      $n = 0
      while ($n -lt $Max) {
        if ($clock.Elapsed.TotalSeconds -ge $ReadBudgetSeconds) { if ($null -ne $Stopped) { $Stopped.Value = $true }; break }
        $rec = $reader.ReadEvent()
        if ($null -eq $rec) { break }
        try { [pscustomobject]@{ At = $rec.TimeCreated.ToUniversalTime(); Id = [int]$rec.Id; Xml = $rec.ToXml() } }
        finally { $rec.Dispose() }
        $n++
      }
    } finally { $reader.Dispose() }
  }

  function Test-LogEnabled([string]$Log) {
    $cfg = New-Object System.Diagnostics.Eventing.Reader.EventLogConfiguration($Log)
    try { $cfg.IsEnabled } finally { $cfg.Dispose() }
  }

  # A value under HKEY_LOCAL_MACHINE, opened without write access. $null when it does not exist.
  function Read-Hklm([string]$Path, [string]$Name) {
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    try {
      $key = $base.OpenSubKey($Path, $false)
      if ($null -eq $key) { return $null }
      try { return , $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) }
      finally { $key.Dispose() }
    } finally { $base.Dispose() }
  }

  function Get-HklmSubKeyNames([string]$Path) {
    $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    try {
      $key = $base.OpenSubKey($Path, $false)
      if ($null -eq $key) { return @() }
      try { return @($key.GetSubKeyNames()) } finally { $key.Dispose() }
    } finally { $base.Dispose() }
  }

  # Advanced adapter settings that may be sent, besides the standardized names that start with "*".
  # Everything else stays on this PC.
  $AdvancedAllow = '(?i)^(Roam|PreferredBand|Band|PowerSav|uAPSD|MIMO|WirelessMode|ChannelWidth|FatChannel|Throughput|BTCoex|Bluetooth|Preamble|AMPDU|ARPOffload|NSOffload|WoWLAN|WakeOn|Sleep|Antenna|BSS|GmodeProtection|Gmode|IbssTx)'

  # <<TEST SEAM>>

  # ----- Facts -----

  function Format-Utc([datetime]$T) { $T.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }

  # Trims, drops control characters and caps the length of text that came from Windows.
  function Limit-Text($V) {
    $s = ([string]$V) -replace '[\x00-\x1f\x7f]', ' '
    $s = $s.Trim()
    if ($s.Length -gt 256) { $s = $s.Substring(0, 256) }
    $s
  }

  function Add-Fact([string]$Id, $Value, [string]$State, [string]$Source, [string]$Privacy = 'local_only', $ObservedAt = $null, $Note = $null, $Policy = $null) {
    if ($State -ne 'ok') { $Value = $null }
    [void]$Sink.Add([ordered]@{
      id = $Id; value = $Value; state = $State; source = $Source; readAt = (Format-Utc ([datetime]::UtcNow))
      observedAt = $ObservedAt; privacy = $Privacy; policy = $Policy; note = $Note
    })
  }

  # Turns an exception into a fact state by its type or code, never by its translated text.
  function Get-FailState($Err) {
    $e = $Err.Exception
    if ($e -is [System.Management.Automation.CommandNotFoundException]) { return 'unsupported' }
    while ($null -ne $e) {
      if ($e -is [System.UnauthorizedAccessException] -or $e -is [System.Security.SecurityException]) { return 'denied' }
      if ($e.GetType().Name -eq 'EventLogNotFoundException') { return 'unsupported' }
      if ($e.GetType().Name -eq 'CimException') {
        switch ([string]$e.NativeErrorCode) {
          'AccessDenied' { return 'denied' }
          'InvalidClass' { return 'unsupported' }
          'InvalidNamespace' { return 'unsupported' }
          'NotSupported' { return 'unsupported' }
          'NotFound' { return 'unsupported' }
        }
      }
      if ($e.HResult -eq -2147024891 -or $e.HResult -eq -2147217405) { return 'denied' }
      $e = $e.InnerException
    }
    'error'
  }

  # Text or number from one place. Missing or empty is not_set.
  function Add-Value([string]$Id, $V, [string]$Source, [string]$Privacy = 'send') {
    if ($null -eq $V) { Add-Fact $Id $null 'not_set' $Source $Privacy; return }
    if ($V -is [string]) {
      $V = Limit-Text $V
      if ($V -eq '') { Add-Fact $Id $null 'not_set' $Source $Privacy; return }
    }
    Add-Fact $Id $V 'ok' $Source $Privacy
  }

  function Add-RegNumber([string]$Id, [string]$Path, [string]$Name, $Policy = $null) {
    $src = "reg:HKLM\$Path\$Name"
    try {
      $v = Read-Hklm $Path $Name
      if ($null -eq $v) { Add-Fact $Id $null 'not_set' $src 'send' $null $null $Policy }
      elseif ($v -is [int]) { Add-Fact $Id ([long][BitConverter]::ToUInt32([BitConverter]::GetBytes([int]$v), 0)) 'ok' $src 'send' $null $null $Policy }
      elseif ($v -is [long]) { Add-Fact $Id ([long]$v) 'ok' $src 'send' $null $null $Policy }
      else { Add-Fact $Id $null 'error' $src 'send' $null 'wrong_type' $Policy }
    } catch { Add-Fact $Id $null (Get-FailState $_) $src 'send' $null $null $Policy }
  }

  # ----- Aliases: the real names go only into $Shared.aliases -----

  function Get-Alias2([string]$Kind, [string]$Real) {
    $key = "$Kind|$Real"
    if (-not $Shared.map.ContainsKey($key)) {
      $Shared.counts[$Kind] = 1 + [int]$Shared.counts[$Kind]
      $name = "$Kind-$($Shared.counts[$Kind])"
      $Shared.map[$key] = $name
      $Shared.aliases[$name] = $Real
    }
    $Shared.map[$key]
  }
  function Get-AdapterAlias([string]$Guid) { Get-Alias2 'adapter' ($Guid.Trim('{', '}', ' ').ToUpperInvariant()) }

  function Get-FileNameOnly([string]$P) {
    $leaf = ($P -split '[\\/]')[-1]
    Limit-Text $leaf
  }

  # ----- Events -----

  # EventData as named fields and as a plain list, because older providers do not name them.
  function Read-EventData([string]$Xml) {
    $named = @{}; $list = New-Object System.Collections.ArrayList; $binary = $null
    try {
      $doc = New-Object System.Xml.XmlDocument
      $doc.XmlResolver = $null
      $doc.LoadXml($Xml)
      foreach ($n in $doc.SelectNodes("/*/*[local-name()='EventData']/*")) {
        if ($n.LocalName -eq 'Data') {
          [void]$list.Add($n.InnerText)
          $name = $n.GetAttribute('Name')
          if ($name) { $named[$name] = $n.InnerText }
        } elseif ($n.LocalName -eq 'Binary') { $binary = $n.InnerText }
      }
    } catch { Write-Verbose 'event data unreadable' }
    [pscustomobject]@{ Named = $named; List = $list; Binary = $binary }
  }

  # Copies only the listed fields.
  function Select-Fields($D, [string[]]$Names) {
    $out = [ordered]@{}
    foreach ($n in $Names) { if ($D.Named.ContainsKey($n) -and $D.Named[$n] -ne '') { $out[$n] = Limit-Text $D.Named[$n] } }
    $out
  }

  # One fact for all events of a provider and ID. $Project returns the allowed data for one event,
  # or $null to leave the event out.
  function Add-EventGroup([string]$Id, [string]$Log, [string]$Provider, [int[]]$EventIds, [string]$Privacy = 'send', [scriptblock]$Project = { [ordered]@{} }) {
    $src = "event:$Provider" + $(if ($EventIds) { '/' + ($EventIds -join ',') } else { '' })
    try {
      $idPart = ''
      if ($EventIds) { $idPart = ' and (' + (($EventIds | ForEach-Object { "EventID=$_" }) -join ' or ') + ')' }
      $xpath = "*[System[Provider[@Name='$Provider']$idPart and TimeCreated[@SystemTime>='$(Format-Utc $Since)']]]"
      $count = 0; $read = 0; $first = $null; $last = $null
      $records = New-Object System.Collections.ArrayList
      $stopped = [ref]$false
      Read-Events $Log $xpath $MaxCount $false $stopped | ForEach-Object {
        $read++
        $data = & $Project (Read-EventData $_.Xml) $_
        if ($null -ne $data) {
          $count++
          $at = Format-Utc $_.At
          if ($null -eq $last) { $last = $at }
          $first = $at
          if ($records.Count -lt $MaxRecords) { [void]$records.Add([ordered]@{ at = $at; eventId = $_.Id; data = $data }) }
        }
      }
      $note = $null
      $enabled = $true
      try { $enabled = [bool](Test-LogEnabled $Log) } catch { $enabled = $true }
      if (-not $enabled) {
        # A switched-off log says nothing about the time it was off.
        if ($count -eq 0) { Add-Fact $Id $null 'unsupported' $src $Privacy $null 'channel_disabled'; return }
        $note = 'channel_disabled'
      }
      # "read" is how many events matched before the field filter. read > 0 with count = 0 means the filter
      # rejected them all, which usually means a field name is wrong.
      $value = [ordered]@{ read = $read; count = $count; truncated = [bool]($read -ge $MaxCount -or $stopped.Value -or $count -gt $records.Count); first = $first; last = $last; records = $records }
      Add-Fact $Id $value 'ok' $src $Privacy $last $note
    } catch { Add-Fact $Id $null (Get-FailState $_) $src $Privacy }
  }
}

# ---------------------------------------------------------------------------------------------
# Collectors, run in this order. wifi.adapters comes before wifi.events, which needs its list.
# ---------------------------------------------------------------------------------------------
$Collectors = [ordered]@{}

$Collectors['system'] = {
  $cv = 'SOFTWARE\Microsoft\Windows NT\CurrentVersion'
  try {
    $build = [string](Read-Hklm $cv 'CurrentBuildNumber'); $ubr = Read-Hklm $cv 'UBR'
    if ($build -and $null -ne $ubr) { $build = "$build.$ubr" }
    Add-Value 'sys.windows.build' $build "reg:HKLM\$cv\CurrentBuildNumber"
    Add-Value 'sys.windows.edition' (Read-Hklm $cv 'EditionID') "reg:HKLM\$cv\EditionID"
    Add-Value 'sys.windows.display_version' (Read-Hklm $cv 'DisplayVersion') "reg:HKLM\$cv\DisplayVersion"
    # The edition id ("Core" is Windows Home, "Professional" is Pro). Lathe reads the id, never the display name,
    # so a PC in any language gives the same answer.
    Add-Value 'sys.windows.edition' (Read-Hklm $cv 'EditionID') "reg:HKLM\$cv\EditionID"
  } catch { Add-Fact 'sys.windows.build' $null (Get-FailState $_) "reg:HKLM\$cv\CurrentBuildNumber" 'send' }

  try {
    $cs = Get-CimInstance Win32_ComputerSystem -Property Manufacturer, Model, PartOfDomain
    Add-Value 'sys.machine.manufacturer' $cs.Manufacturer 'cim:Win32_ComputerSystem'
    Add-Value 'sys.machine.model' $cs.Model 'cim:Win32_ComputerSystem'
    Add-Fact 'sys.domain_joined' ([bool]$cs.PartOfDomain) 'ok' 'cim:Win32_ComputerSystem' 'send'
  } catch {
    $st = Get-FailState $_
    Add-Fact 'sys.machine.model' $null $st 'cim:Win32_ComputerSystem' 'send'
    Add-Fact 'sys.domain_joined' $null $st 'cim:Win32_ComputerSystem' 'send'
  }

  # Device management enrolments (Intune and similar). Counts subkeys that name a management provider.
  $enr = 'SOFTWARE\Microsoft\Enrollments'
  try {
    $n = 0
    foreach ($k in @(Get-HklmSubKeyNames $enr)) { if ([string](Read-Hklm "$enr\$k" 'ProviderID')) { $n++ } }
    Add-Fact 'sys.mdm_enrollments' ([long]$n) 'ok' "reg:HKLM\$enr" 'send'
  } catch { Add-Fact 'sys.mdm_enrollments' $null (Get-FailState $_) "reg:HKLM\$enr" 'send' }

  try {
    $b = Get-CimInstance Win32_BIOS -Property SMBIOSBIOSVersion, ReleaseDate
    Add-Value 'sys.bios.version' $b.SMBIOSBIOSVersion 'cim:Win32_BIOS'
    $d = $null; if ($b.ReleaseDate) { $d = (Format-Utc $b.ReleaseDate).Substring(0, 10) }
    Add-Value 'sys.bios.date' $d 'cim:Win32_BIOS'
  } catch { Add-Fact 'sys.bios.version' $null (Get-FailState $_) 'cim:Win32_BIOS' 'send' }

  try {
    $c = Get-CimInstance Win32_Processor -Property Name | Select-Object -First 1
    Add-Value 'sys.cpu.name' $c.Name 'cim:Win32_Processor'
  } catch { Add-Fact 'sys.cpu.name' $null (Get-FailState $_) 'cim:Win32_Processor' 'send' }

  try {
    $n = 0
    foreach ($g in @(Get-CimInstance Win32_VideoController -Property Name, DriverVersion, DriverDate)) {
      $n++
      Add-Value "sys.gpu.name#gpu-$n" $g.Name 'cim:Win32_VideoController'
      Add-Value "sys.gpu.driver_version#gpu-$n" $g.DriverVersion 'cim:Win32_VideoController'
      if ($g.DriverDate -is [datetime]) { Add-Value "sys.gpu.driver_date#gpu-$n" (Format-Utc $g.DriverDate) 'cim:Win32_VideoController' }
    }
  } catch { Add-Fact 'sys.gpu.name' $null (Get-FailState $_) 'cim:Win32_VideoController' 'send' }

  try { Add-Fact 'sys.has_battery' ([bool](@(Get-CimInstance Win32_Battery -Property Availability).Count -gt 0)) 'ok' 'cim:Win32_Battery' 'send' }
  catch { Add-Fact 'sys.has_battery' $null (Get-FailState $_) 'cim:Win32_Battery' 'send' }

  # Anti-cheat readiness. Secure Boot is read from the registry (no admin needed); a PC in legacy BIOS mode has no
  # such value, which is "not set", not "off". The TPM query may be denied without admin rights.
  Add-RegNumber 'sys.secure_boot' 'SYSTEM\CurrentControlSet\Control\SecureBoot\State' 'UEFISecureBootEnabled'
  try {
    $t = @(Get-CimInstance -Namespace 'root/cimv2/Security/MicrosoftTpm' -ClassName Win32_Tpm -Property SpecVersion) | Select-Object -First 1
    if ($null -ne $t) {
      Add-Fact 'sys.tpm.present' $true 'ok' 'cim:Win32_Tpm' 'send'
      Add-Value 'sys.tpm.version' ([string]$t.SpecVersion -split ',' | Select-Object -First 1) 'cim:Win32_Tpm'
    } else {
      # An empty answer may only mean the query was not allowed to see the TPM. "No TPM" is said only when a
      # second source that any user can read agrees: no TPM device in the device list. The device is matched by its
      # hardware id (not its display name, which is translated), and when Windows is not in English and nothing
      # matched, the answer stays "unconfirmed" rather than a false "no TPM".
      $dev = @(Get-CimInstance Win32_PnPEntity -Filter "DeviceID LIKE 'ACPI\\MSFT0101%' OR DeviceID LIKE 'ACPI\\IFX0%' OR DeviceID LIKE 'ACPI\\NTC0%' OR DeviceID LIKE 'ACPI\\STM0%' OR DeviceID LIKE 'ACPI\\INT340%' OR DeviceID LIKE 'ACPI\\MSFT0200%' OR Name LIKE '%Trusted Platform Module%'" -Property Name)
      $english = $false
      try { $english = ((Get-UICulture).TwoLetterISOLanguageName -eq 'en') } catch { }
      if ($dev.Count -eq 0 -and $english) { Add-Fact 'sys.tpm.present' $false 'ok' 'cim:Win32_Tpm+Win32_PnPEntity' 'send' }
      else { Add-Fact 'sys.tpm.present' $null 'not_set' 'cim:Win32_Tpm' 'send' $null 'unconfirmed' }
    }
  } catch { Add-Fact 'sys.tpm.present' $null (Get-FailState $_) 'cim:Win32_Tpm' 'send' }
  try {
    $sd = $env:SystemDrive; if (-not $sd) { $sd = 'C:' }
    $v = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$sd'" -Property FreeSpace
    if ($v -and $null -ne $v.FreeSpace) { Add-Fact 'disk.system_free_gb' ([long][math]::Floor($v.FreeSpace / 1GB)) 'ok' 'cim:Win32_LogicalDisk' 'send' }
    else { Add-Fact 'disk.system_free_gb' $null 'unsupported' 'cim:Win32_LogicalDisk' 'send' }
  } catch { Add-Fact 'disk.system_free_gb' $null (Get-FailState $_) 'cim:Win32_LogicalDisk' 'send' }

  # Whether the Documents folder lives inside OneDrive (Known Folder Move). Only yes or no is kept; the path has the
  # user name in it and is never stored.
  try {
    $doc = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -Name Personal -ErrorAction Stop).Personal
    Add-Fact 'sys.documents_in_onedrive' ([bool]([string]$doc -match '(?i)\\OneDrive')) 'ok' 'reg:HKCU\User Shell Folders\Personal' 'send'
  } catch { Add-Fact 'sys.documents_in_onedrive' $null (Get-FailState $_) 'reg:HKCU\User Shell Folders\Personal' 'send' }

  try { Add-Value 'sys.boot_time' (Format-Utc (Get-CimInstance Win32_OperatingSystem -Property LastBootUpTime).LastBootUpTime) 'cim:Win32_OperatingSystem' }
  catch { Add-Fact 'sys.boot_time' $null (Get-FailState $_) 'cim:Win32_OperatingSystem' 'send' }
}

$Collectors['logs'] = {
  $logs = [ordered]@{
    system = 'System'; application = 'Application'; wlan = 'Microsoft-Windows-WLAN-AutoConfig/Operational'
    pnp = 'Microsoft-Windows-Kernel-PnP/Configuration'; dhcp = 'Microsoft-Windows-Dhcp-Client/Admin'
  }
  foreach ($k in $logs.Keys) {
    $src = "api:EventLogReader/$($logs[$k])"
    try {
      $r = @(Read-Events $logs[$k] '*' 1 $true)
      if ($r.Count -eq 0) {
        $on = $true
        try { $on = [bool](Test-LogEnabled $logs[$k]) } catch { $on = $true }
        if ($on) { Add-Fact "log.oldest#$k" $null 'not_set' $src 'send' $null 'log_empty' }
        else { Add-Fact "log.oldest#$k" $null 'unsupported' $src 'send' $null 'channel_disabled' }
      }
      else { Add-Fact "log.oldest#$k" (Format-Utc $r[0].At) 'ok' $src 'send' }
    } catch { Add-Fact "log.oldest#$k" $null (Get-FailState $_) $src 'send' }
  }
}

$Collectors['crash.events'] = {
  Add-EventGroup 'crash.unclean_restart' 'System' 'Microsoft-Windows-Kernel-Power' 41 'send' {
    param($d) Select-Fields $d 'BugcheckCode', 'BugcheckParameter1', 'BugcheckParameter2', 'BugcheckParameter3', 'BugcheckParameter4', 'PowerButtonTimestamp', 'SleepInProgress'
  }
  # First field: "0x0000009f (0x..., 0x..., 0x..., 0x...)". Second: the dump's path.
  Add-EventGroup 'crash.bugcheck' 'System' 'Microsoft-Windows-WER-SystemErrorReporting' 1001 'send' {
    param($d)
    $o = [ordered]@{}
    $p1 = $d.Named['param1']; if (-not $p1 -and $d.List.Count -gt 0) { $p1 = $d.List[0] }
    $p2 = $d.Named['param2']; if (-not $p2 -and $d.List.Count -gt 1) { $p2 = $d.List[1] }
    if ($p1 -and $p1 -match '^\s*(0x[0-9a-fA-F]+)\s*(?:\(([0-9a-fA-Fx, ]*)\))?') {
      $o.StopCode = $Matches[1].ToLowerInvariant()
      if ($Matches[2]) { $o.Parameters = $Matches[2] }
    }
    if ($p2) { $o.DumpFile = Get-FileNameOnly $p2 }
    $o
  }
  # Windows' own suspect for a crash. A lead, not proof.
  Add-EventGroup 'crash.suspected_driver' 'System' 'Microsoft-Windows-WER-SystemErrorReporting' 1019 'send' {
    param($d) $o = [ordered]@{}; if ($d.Named['SuspectedDriver']) { $o.SuspectedDriver = Get-FileNameOnly $d.Named['SuspectedDriver'] }; $o
  }
  # 1000: crashed, no full dump saved. 1006: no dump saved. 1018: dump deleted for lack of disk space.
  Add-EventGroup 'crash.dump_problem' 'System' 'Microsoft-Windows-WER-SystemErrorReporting' 1000, 1006, 1018
  Add-EventGroup 'hw.thermal_shutdown' 'System' 'Microsoft-Windows-Kernel-Power' 86
  # All fields are unnamed and the date text is translated, so only the event's own time is used.
  Add-EventGroup 'crash.unexpected_shutdown' 'System' 'EventLog' 6008
  # First field: "C:\path\program.exe (PC-NAME)". The PC name and the user name are dropped.
  Add-EventGroup 'crash.planned_shutdown' 'System' 'User32' 1074 'send' {
    param($d)
    $o = [ordered]@{}
    $p1 = $d.Named['param1']; if (-not $p1 -and $d.List.Count -gt 0) { $p1 = $d.List[0] }
    $p4 = $d.Named['param4']; if (-not $p4 -and $d.List.Count -gt 3) { $p4 = $d.List[3] }
    if ($p1) { $o.Process = Get-FileNameOnly (([string]$p1) -replace '\s*\([^()]*\)\s*$', '') }
    if ($p4 -and $p4 -match '^0x[0-9a-fA-F]+$') { $o.ReasonCode = $p4 }
    $o
  }
  Add-EventGroup 'crash.dump_setup_failed' 'System' 'volmgr' 46
  Add-EventGroup 'crash.dump_write_failed' 'System' 'volmgr' 161
  foreach ($n in 17, 18, 19, 20, 46, 47) {
    Add-EventGroup "hw.whea#$n" 'System' 'Microsoft-Windows-WHEA-Logger' $n 'send' {
      param($d) Select-Fields $d 'ErrorSource', 'ErrorType', 'ApicId', 'MCABank', 'MciStat', 'PrimaryDeviceName'
    }
  }
  Add-EventGroup 'gpu.timeout' 'System' 'Display' 4101 'send' {
    param($d) $o = [ordered]@{}; if ($d.List.Count -gt 0) { $o.Driver = Get-FileNameOnly $d.List[0] }; $o
  }
  Add-EventGroup 'gpu.driver_event#nvidia' 'System' 'nvlddmkm' @()
  Add-EventGroup 'gpu.driver_event#amd' 'System' 'amdwddmg' @()
  # Fields in order: program, version, stamp, module, version, stamp, exception code. Newer builds name them.
  Add-EventGroup 'app.crash' 'Application' 'Application Error' 1000 'send' {
    param($d)
    $o = [ordered]@{}
    $app = $d.Named['AppName']; if (-not $app -and $d.List.Count -gt 0) { $app = $d.List[0] }
    $mod = $d.Named['ModuleName']; if (-not $mod -and $d.List.Count -gt 3) { $mod = $d.List[3] }
    $exc = $d.Named['ExceptionCode']; if (-not $exc -and $d.List.Count -gt 6) { $exc = $d.List[6] }
    if ($app) { $o.App = Get-FileNameOnly $app }
    if ($mod) { $o.Module = Get-FileNameOnly $mod }
    if ($exc -and $exc -match '^(0x)?[0-9a-fA-F]+$') { $o.ExceptionCode = $exc }
    $o
  }
  Add-EventGroup 'app.hang' 'Application' 'Application Hang' 1002 'send' {
    param($d)
    $o = [ordered]@{}
    $app = $d.Named['AppName']; if (-not $app -and $d.List.Count -gt 0) { $app = $d.List[0] }
    if ($app) { $o.App = Get-FileNameOnly $app }
    $o
  }
  # Disk retries and resets. A few are normal; many point to the drive, cable or controller.
  Add-EventGroup 'disk.event#153' 'System' 'disk' 153
  Add-EventGroup 'disk.event#129' 'System' 'disk' 129
  # The firmware says it is limiting the processor (Warning). Only the count and times matter; no data is kept.
  Add-EventGroup 'cpu.firmware_limited' 'System' 'Microsoft-Windows-Kernel-Processor-Power' 37
  # Windows says it diagnosed a low virtual memory condition (Resource-Exhaustion-Detector 2004). Only the times matter;
  # the event also names the biggest memory users, and none of that is kept.
  Add-EventGroup 'mem.low_virtual' 'System' 'Microsoft-Windows-Resource-Exhaustion-Detector' 2004
  # Windows failed to install an update. Only the times are kept: no update names, no error text.
  Add-EventGroup 'update.install_failed' 'System' 'Microsoft-Windows-WindowsUpdateClient' 20
}

$Collectors['errors.recurring'] = {
  # Every Error-level event of the window in System and Application, counted by log, source and event id.
  # Only counts, first and last time and the number of different days are kept; no message text and no data.
  $src = 'event:System,Application/level=2'
  try {
    $groups = @{}; $read = 0; $truncated = $false; $last = $null
    foreach ($log in 'System', 'Application') {
      $xpath = "*[System[Level=2 and TimeCreated[@SystemTime>='$(Format-Utc $Since)']]]"
      $n = 0
      Read-Events $log $xpath $MaxCount $false | ForEach-Object {
        $n++; $read++
        $m = [regex]::Match($_.Xml, "<Provider Name=['""]([^'""]*)['""]")
        if (-not $m.Success) { return }
        $name = Limit-Text $m.Groups[1].Value
        $key = "$log|$name|$($_.Id)"
        $at = Format-Utc $_.At
        if (-not $groups.ContainsKey($key)) {
          $groups[$key] = @{ log = $log; source = $name; eventId = $_.Id; count = 0; days = (New-Object 'System.Collections.Generic.HashSet[string]'); first = $at; last = $at }
        }
        $g = $groups[$key]
        $g.count++
        [void]$g.days.Add($at.Substring(0, 10))
        # Newest first, so the first event seen is the latest and the one seen now is the earliest so far.
        $g.first = $at
        if ($null -eq $last -or $at -gt $last) { $last = $at }
      }
      if ($n -ge $MaxCount) { $truncated = $true }
    }
    $top = @($groups.Values | Sort-Object { $_.count } -Descending | Select-Object -First 200 | ForEach-Object {
      [ordered]@{ log = $_.log; source = $_.source; eventId = $_.eventId; count = $_.count; days = $_.days.Count; first = $_.first; last = $_.last }
    })
    $value = [ordered]@{ read = $read; truncated = $truncated; groups = $top }
    Add-Fact 'errors.recurring' $value 'ok' $src 'local_only' $last
  } catch { Add-Fact 'errors.recurring' $null (Get-FailState $_) $src 'local_only' }
}

$Collectors['crash.files'] = {
  # The start of a 64-bit dump (DUMP_HEADER64): "PAGEDU64", stop code at 0x38, four parameters from
  # 0x40, crash time at 0xFA8 and uptime at 0x1030, both in units of 100 nanoseconds.
  function Read-DumpHeader([string]$Path) {
    $buf = New-Object byte[] 4160
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
    try {
      $got = 0
      while ($got -lt $buf.Length) { $r = $fs.Read($buf, $got, $buf.Length - $got); if ($r -le 0) { break }; $got += $r }
    } finally { $fs.Dispose() }
    if ($got -lt $buf.Length -or [Text.Encoding]::ASCII.GetString($buf, 0, 8) -ne 'PAGEDU64') { return $null }
    $at = $null
    try {
      $t = [datetime]::FromFileTimeUtc([BitConverter]::ToInt64($buf, 0xFA8))
      if ($t.Year -ge 2015 -and $t -le $Now.AddDays(2)) { $at = Format-Utc $t }
    } catch { Write-Verbose 'no usable time in dump' }
    $up = [BitConverter]::ToInt64($buf, 0x1030)
    $values = New-Object System.Collections.ArrayList
    [void]$values.Add("file=$(Get-FileNameOnly $Path)")
    [void]$values.Add(('stop=0x{0:x8}' -f [BitConverter]::ToUInt32($buf, 0x38)))
    foreach ($i in 0..3) { [void]$values.Add(('p{0}=0x{1:x}' -f ($i + 1), [BitConverter]::ToUInt64($buf, 0x40 + 8 * $i))) }
    if ($up -gt 0 -and $up -lt 315360000000000) { [void]$values.Add("uptime_s=$([long][Math]::Floor($up / 10000000))") }
    [pscustomobject]@{ At = $at; Values = $values }
  }

  $dir = Join-Path $WinDir 'Minidump'
  $src = 'file:Minidump'
  try {
    $files = @()
    try { $files = @((New-Object IO.DirectoryInfo($dir)).GetFiles('*.dmp') | Where-Object { $_.LastWriteTimeUtc -ge $Since } | Sort-Object LastWriteTimeUtc -Descending) }
    catch { if ($_.Exception.GetBaseException() -isnot [IO.DirectoryNotFoundException]) { throw } }
    Add-Fact 'crash.dump_count' $files.Count 'ok' $src 'send'
    $n = 0
    foreach ($f in ($files | Select-Object -First 20)) {
      $n++
      try {
        $h = Read-DumpHeader $f.FullName
        if ($null -eq $h) { Add-Fact "crash.dump#$n" $null 'error' $src 'send' $null 'not_a_dump' }
        else { Add-Fact "crash.dump#$n" $h.Values 'ok' $src 'send' $h.At }
      } catch { Add-Fact "crash.dump#$n" $null (Get-FailState $_) $src 'send' }
    }
  } catch { Add-Fact 'crash.dump_count' $null (Get-FailState $_) $src 'send' }

  try {
    # Listing the folder, not File.Exists, which answers "no" when access is denied.
    $full = @((New-Object IO.DirectoryInfo($WinDir)).GetFiles('MEMORY.DMP'))
    Add-Fact 'crash.full_dump_present' ([bool]($full.Count -gt 0)) 'ok' 'file:Windows' 'send'
  } catch { Add-Fact 'crash.full_dump_present' $null (Get-FailState $_) 'file:Windows' 'send' }

  try {
    $live = @()
    try { $live = @((New-Object IO.DirectoryInfo((Join-Path $WinDir 'LiveKernelReports'))).GetFiles('*.dmp', [IO.SearchOption]::AllDirectories) | Where-Object { $_.LastWriteTimeUtc -ge $Since }) }
    catch { if ($_.Exception.GetBaseException() -isnot [IO.DirectoryNotFoundException]) { throw } }
    Add-Fact 'gpu.live_report_count' $live.Count 'ok' 'file:LiveKernelReports' 'send'
  } catch { Add-Fact 'gpu.live_report_count' $null (Get-FailState $_) 'file:LiveKernelReports' 'send' }
}

$Collectors['startup'] = {
  # Programs that start with Windows, from the three Run keys (not the Startup folder, scheduled tasks or services).
  # For each: the entry's name, the program's file name (never the folder, which can hold a user name), which key it
  # came from, and who signed the file. The signature is read from the file itself with no online check, so nothing
  # leaves the PC; a file whose signature lives in a Windows catalog shows as "none" here, and "none" is not "bad".
  $src = 'reg:Run keys; file:embedded signature'
  try {
    $keys = @(
      @('HKLM Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'),
      @('HKLM Run (32-bit)', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'),
      @('HKCU Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'))
    $n = 0; $skip = 'PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider'
    foreach ($k in $keys) {
      $props = Get-ItemProperty -LiteralPath $k[1] -ErrorAction SilentlyContinue
      if (-not $props) { continue }
      foreach ($p in $props.PSObject.Properties) {
        if ($p.MemberType -ne 'NoteProperty' -or $skip -contains $p.Name -or $n -ge 60) { continue }
        $cmd = [string]$p.Value; $exe = $null
        if ($cmd -match '^\s*"([^"]+)"') { $exe = $Matches[1] }
        elseif ($cmd -match '^\s*(.+?\.(?:exe|com|bat|cmd))(\s|$)') { $exe = $Matches[1] }
        $program = $null; $publisher = $null; $sig = 'unknown'
        if ($exe) {
          $exe = [Environment]::ExpandEnvironmentVariables($exe)
          $program = Limit-Text (Split-Path -Leaf $exe)
          if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { $sig = 'missing' }
          else {
            try {
              $c = [Security.Cryptography.X509Certificates.X509Certificate]::CreateFromSignedFile($exe)
              $sig = 'embedded'
              $m = [regex]::Match([string]$c.Subject, '(?:^|, )CN=(?:"([^"]+)"|([^,]+))')
              if ($m.Success) { $publisher = Limit-Text ($m.Groups[1].Value + $m.Groups[2].Value) }
            } catch { if ($_.Exception.HResult -eq -2146885623) { $sig = 'none' } }
          }
        }
        $n++
        Add-Fact "startup.entry#$n" ([ordered]@{ name = (Limit-Text $p.Name); program = $program; from = $k[0]; signature = $sig; publisher = $publisher }) 'ok' $src 'local_only'
      }
    }
    if ($n -eq 0) { Add-Fact 'startup.entry#0' $null 'not_set' $src 'local_only' }
  } catch { Add-Fact 'startup.entry#0' $null (Get-FailState $_) $src 'local_only' }
}

$Collectors['devices'] = {
  # The parts of this PC by model name: graphics, monitors, audio, USB controllers, drives and physical network
  # adapters. Names only. No serial numbers, MAC addresses or IP addresses are asked for. A list that could not
  # be read is null, so the report says "not checked" and never "none".
  $src = 'cim:devices'
  function Names($Block) {
    try { @(& $Block | ForEach-Object { Limit-Text $_ } | Where-Object { $_ } | Select-Object -Unique | Select-Object -First 20) }
    catch { $null }
  }
  $monitors = Names {
    Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop | ForEach-Object {
      $n = -join ($_.UserFriendlyName | Where-Object { $_ -gt 0 } | ForEach-Object { [char]$_ })
      $m = -join ($_.ManufacturerName | Where-Object { $_ -gt 0 } | ForEach-Object { [char]$_ })
      if ($n) { ($m + ' ' + $n).Trim() } elseif ($m) { $m }
    }
  }
  $value = [ordered]@{
    gpu = Names { (Get-CimInstance Win32_VideoController -Property Name -ErrorAction Stop).Name }
    monitors = $monitors
    audio = Names { (Get-CimInstance Win32_SoundDevice -Property Name -ErrorAction Stop).Name }
    usb_controllers = Names { (Get-CimInstance Win32_USBController -Property Name -ErrorAction Stop).Name }
    drives = Names { (Get-CimInstance Win32_DiskDrive -Property Model -ErrorAction Stop).Model }
    network = Names { (Get-NetAdapter -Physical -ErrorAction Stop).InterfaceDescription }
  }
  Add-Fact 'device.inventory' $value 'ok' $src 'local_only'
}

$Collectors['defender'] = {
  # Folders Windows Security is told not to scan (Get-MpPreference ExclusionPath). Windows only shows them to an
  # administrator: without admin the answer is a text starting "N/A", which is reported as denied. Only the number of
  # exclusions and the last two parts of those that sit in a game library are kept, never a user name or a full path.
  $src = 'ps:Get-MpPreference/ExclusionPath'
  try {
    $paths = @((Get-MpPreference -ErrorAction Stop).ExclusionPath | Where-Object { $_ })
    if ($paths.Count -gt 0 -and ([string]$paths[0]) -like 'N/A*') { Add-Fact 'defender.exclusions' $null 'denied' $src 'local_only' $null 'needs_admin' }
    else {
      $games = @()
      foreach ($p in $paths) {
        $parts = ([string]$p).TrimEnd('\').Split('\')
        if (([string]$p) -match '(?i)\\(steamapps|Epic Games|GOG Galaxy\\Games|GOG Games|XboxGames|Riot Games|Battle\.net)(\\|$)' -and $parts.Count -ge 2) {
          $games += ($parts[($parts.Count - 2)..($parts.Count - 1)] -join '\')
        }
      }
      Add-Fact 'defender.exclusions' ([ordered]@{ count = [int]$paths.Count; game_folders = @($games | Select-Object -First 20) }) 'ok' $src 'local_only'
    }
  } catch { Add-Fact 'defender.exclusions' $null (Get-FailState $_) $src 'local_only' }
}

$Collectors['reliability'] = {
  # Windows' own Reliability Monitor records (Win32_ReliabilityRecords): application failures, Windows failures and
  # other failures, as the "Reliability history" page shows them. Only the source name, the event number and the
  # product name are kept; the message text is never read. Local only.
  $src = 'cim:Win32_ReliabilityRecords'
  try {
    $dmtf = [Management.ManagementDateTimeConverter]::ToDmtfDateTime($Since)
    $all = @(Get-CimInstance Win32_ReliabilityRecords -Filter "TimeGenerated >= '$dmtf'" -Property SourceName, EventIdentifier, ProductName, TimeGenerated -ErrorAction Stop | Sort-Object TimeGenerated -Descending)
    $records = New-Object System.Collections.ArrayList
    foreach ($r in $all) {
      if ($records.Count -ge $MaxRecords) { break }
      [void]$records.Add([ordered]@{ at = (Format-Utc $r.TimeGenerated); eventId = [int]$r.EventIdentifier; data = [ordered]@{ Source = (Limit-Text $r.SourceName); Product = (Limit-Text $r.ProductName) } })
    }
    $first = $null; $last = $null
    if ($records.Count -gt 0) { $last = $records[0].at; $first = $records[$records.Count - 1].at }
    $value = [ordered]@{ read = [int]$all.Count; count = [int]$records.Count; truncated = [bool]($all.Count -gt $records.Count); first = $first; last = $last; records = @($records) }
    Add-Fact 'reliability.records' $value 'ok' $src 'local_only' $last
  } catch { Add-Fact 'reliability.records' $null (Get-FailState $_) $src 'local_only' }
}

$Collectors['crash.config'] = {
  $cc = 'SYSTEM\CurrentControlSet\Control\CrashControl'
  Add-RegNumber 'crash.config.dump_type' $cc 'CrashDumpEnabled'
  Add-RegNumber 'crash.config.auto_reboot' $cc 'AutoReboot'
  Add-RegNumber 'crash.config.overwrite' $cc 'Overwrite'
  $gd = 'SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
  Add-RegNumber 'gpu.config.tdr_level' $gd 'TdrLevel'
  Add-RegNumber 'gpu.config.tdr_delay' $gd 'TdrDelay'
  $mm = 'SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management'
  # Driver Verifier left on: the list of drivers it checks ("*" means all).
  $vsrc = "reg:HKLM\$mm\VerifyDrivers"
  try {
    $vv = [string](Read-Hklm $mm 'VerifyDrivers')
    if (-not $vv.Trim()) { Add-Fact 'driver.verifier.drivers' $null 'not_set' $vsrc 'send' }
    else {
      $vl = New-Object System.Collections.ArrayList
      foreach ($x in ($vv -split '\s+')) { if ($x) { [void]$vl.Add((Limit-Text $x)) } }
      Add-Fact 'driver.verifier.drivers' $vl 'ok' $vsrc 'send'
    }
  } catch { Add-Fact 'driver.verifier.drivers' $null (Get-FailState $_) $vsrc 'send' }
  $src = "reg:HKLM\$mm\PagingFiles"
  try {
    $v = Read-Hklm $mm 'PagingFiles'
    if ($null -eq $v) { Add-Fact 'crash.config.page_files' $null 'not_set' $src 'send' }
    else {
      $list = New-Object System.Collections.ArrayList
      foreach ($s in @($v)) { if (([string]$s).Trim()) { [void]$list.Add((Limit-Text $s)) } }
      Add-Fact 'crash.config.page_files' $list 'ok' $src 'send'
    }
  } catch { Add-Fact 'crash.config.page_files' $null (Get-FailState $_) $src 'send' }
}

# How long each Windows start took, from Windows' own startup timing (milliseconds). Only the times are read.
$Collectors['boot'] = {
  Add-EventGroup 'boot.time' 'Microsoft-Windows-Diagnostics-Performance/Operational' 'Microsoft-Windows-Diagnostics-Performance' 100 'send' {
    param($d) Select-Fields $d 'BootTime', 'MainPathBootTime', 'BootPostBootTime'
  }
}

# What each drive says about itself. Drives are numbered; names and serial numbers are never read into facts.
# The reliability counters often need administrator rights; when denied they stay "not checked".
$Collectors['storage'] = {
  try {
    $n = 0
    foreach ($d in @(Get-PhysicalDisk | Sort-Object DeviceId)) {
      $n++; $id = "disk-$n"
      $h = [string]$d.HealthStatus
      if ($h -in @('Healthy', 'Warning', 'Unhealthy')) { Add-Fact "disk.health#$id" $h 'ok' 'cim:MSFT_PhysicalDisk' 'send' }
      else { Add-Fact "disk.health#$id" $null 'unsupported' 'cim:MSFT_PhysicalDisk' 'send' }
      try {
        $r = $d | Get-StorageReliabilityCounter
        if ($null -ne $r.Wear) { Add-Fact "disk.wear#$id" ([long]$r.Wear) 'ok' 'cim:MSFT_StorageReliabilityCounter' 'send' }
        else { Add-Fact "disk.wear#$id" $null 'not_set' 'cim:MSFT_StorageReliabilityCounter' 'send' }
        if ($null -ne $r.ReadErrorsUncorrected -or $null -ne $r.WriteErrorsUncorrected) {
          Add-Fact "disk.media_errors#$id" ([long]$r.ReadErrorsUncorrected + [long]$r.WriteErrorsUncorrected) 'ok' 'cim:MSFT_StorageReliabilityCounter' 'send'
        } else { Add-Fact "disk.media_errors#$id" $null 'not_set' 'cim:MSFT_StorageReliabilityCounter' 'send' }
        # Not full SMART: the summary Windows keeps. Any field can be blank (USB drives, some NVMe); a blank is
        # "not set", never 0. Only uncorrected errors, wear and a very long single request (over 10 s) raise a finding.
        $src = 'cim:MSFT_StorageReliabilityCounter'
        if ($null -ne $r.Temperature) { Add-Fact "disk.temp#$id" ([long]$r.Temperature) 'ok' $src 'send' } else { Add-Fact "disk.temp#$id" $null 'not_set' $src 'send' }
        if ($null -ne $r.PowerOnHours) { Add-Fact "disk.power_on_hours#$id" ([long]$r.PowerOnHours) 'ok' $src 'send' } else { Add-Fact "disk.power_on_hours#$id" $null 'not_set' $src 'send' }
        $cor = @($r.ReadErrorsCorrected, $r.WriteErrorsCorrected) | Where-Object { $null -ne $_ }   # sum only what the drive reported
        if (@($cor).Count -gt 0) {
          Add-Fact "disk.errors_corrected#$id" ([long](($cor | Measure-Object -Sum).Sum)) 'ok' $src 'send'
        } else { Add-Fact "disk.errors_corrected#$id" $null 'not_set' $src 'send' }
        $lat = @($r.ReadLatencyMax, $r.WriteLatencyMax) | Where-Object { $null -ne $_ } | ForEach-Object { [long]$_ } | Sort-Object -Descending | Select-Object -First 1
        if ($null -ne $lat) { Add-Fact "disk.latency_max_ms#$id" $lat 'ok' $src 'send' } else { Add-Fact "disk.latency_max_ms#$id" $null 'not_set' $src 'send' }
      } catch {
        $st = Get-FailState $_
        Add-Fact "disk.wear#$id" $null $st 'cim:MSFT_StorageReliabilityCounter' 'send'
        Add-Fact "disk.media_errors#$id" $null $st 'cim:MSFT_StorageReliabilityCounter' 'send'
        foreach ($x in 'temp', 'power_on_hours', 'errors_corrected', 'latency_max_ms') { Add-Fact "disk.$x#$id" $null $st 'cim:MSFT_StorageReliabilityCounter' 'send' }
      }
    }
  } catch { Add-Fact 'disk.health#disk-1' $null (Get-FailState $_) 'cim:MSFT_PhysicalDisk' 'send' }
}

# Installed memory: how much, how many modules, the speed it runs at and the speed the modules report. Only
# Capacity, Speed and ConfiguredClockSpeed are read; serial numbers, part numbers and slot names never are.
# Blank or zero speeds are "not set", never 0.
$Collectors['memory'] = {
  $src = 'cim:Win32_PhysicalMemory'
  try {
    $m = @(Get-CimInstance Win32_PhysicalMemory -Property Capacity, Speed, ConfiguredClockSpeed)
    if ($m.Count -eq 0) {
      foreach ($x in 'total_bytes', 'module_count', 'configured_mts', 'rated_mts') { Add-Fact "ram.$x" $null 'unsupported' $src 'send' }
    } else {
      $cap = @($m | Where-Object { $_.Capacity -gt 0 } | ForEach-Object { [long]$_.Capacity })
      if ($cap.Count -gt 0) { Add-Fact 'ram.total_bytes' ([long](($cap | Measure-Object -Sum).Sum)) 'ok' $src 'send' } else { Add-Fact 'ram.total_bytes' $null 'not_set' $src 'send' }
      Add-Fact 'ram.module_count' $m.Count 'ok' $src 'send'
      # The lowest value across modules: the slowest module sets the speed the others run at.
      $cfg = @($m | Where-Object { $_.ConfiguredClockSpeed -gt 0 } | ForEach-Object { [long]$_.ConfiguredClockSpeed })
      $rated = @($m | Where-Object { $_.Speed -gt 0 } | ForEach-Object { [long]$_.Speed })
      if ($cfg.Count -gt 0) { Add-Fact 'ram.configured_mts' ([long]($cfg | Measure-Object -Minimum).Minimum) 'ok' $src 'send' } else { Add-Fact 'ram.configured_mts' $null 'not_set' $src 'send' }
      if ($rated.Count -gt 0) { Add-Fact 'ram.rated_mts' ([long]($rated | Measure-Object -Minimum).Minimum) 'ok' $src 'send' } else { Add-Fact 'ram.rated_mts' $null 'not_set' $src 'send' }
    }
  } catch {
    $st = Get-FailState $_
    foreach ($x in 'total_bytes', 'module_count', 'configured_mts', 'rated_mts') { Add-Fact "ram.$x" $null $st $src 'send' }
  }
}

# Battery wear: what the battery was designed to hold against what it holds now (milliwatt-hours). A PC with no
# battery has no such records and the facts read "not set". Nothing is written.
$Collectors['battery'] = {
  try {
    $d = @(Get-CimInstance -Namespace 'root/wmi' -ClassName BatteryStaticData) | Select-Object -First 1
    $f = @(Get-CimInstance -Namespace 'root/wmi' -ClassName BatteryFullChargedCapacity) | Select-Object -First 1
    if ($null -ne $d -and $null -ne $d.DesignedCapacity) { Add-Fact 'battery.design_capacity' ([long]$d.DesignedCapacity) 'ok' 'cim:BatteryStaticData' 'send' }
    else { Add-Fact 'battery.design_capacity' $null 'not_set' 'cim:BatteryStaticData' 'send' }
    if ($null -ne $f -and $null -ne $f.FullChargedCapacity) { Add-Fact 'battery.full_capacity' ([long]$f.FullChargedCapacity) 'ok' 'cim:BatteryFullChargedCapacity' 'send' }
    else { Add-Fact 'battery.full_capacity' $null 'not_set' 'cim:BatteryFullChargedCapacity' 'send' }
  } catch {
    $st = Get-FailState $_
    Add-Fact 'battery.design_capacity' $null $st 'cim:BatteryStaticData' 'send'
    Add-Fact 'battery.full_capacity' $null $st 'cim:BatteryFullChargedCapacity' 'send'
  }
}

$Collectors['wifi.adapters'] = {
  $src = 'cim:MSFT_NetAdapter'
  try { $all = @(Get-NetAdapter) }
  catch {
    $st = Get-FailState $_
    Add-Fact 'wifi.adapter_count' $null $st $src 'send'
    Add-Fact 'net.virtual_adapters' $null $st $src
    return
  }
  # NDIS medium 9 is native 802.11 and 1 is the older wireless type.
  $wifi = @($all | Where-Object { ($_.NdisPhysicalMedium -eq 9 -or $_.NdisPhysicalMedium -eq 1) -and $_.Virtual -ne $true })
  Add-Fact 'wifi.adapter_count' $wifi.Count 'ok' $src 'send'
  $virt = New-Object System.Collections.ArrayList
  foreach ($a in $all) { if ($a.Virtual -eq $true) { [void]$virt.Add((Limit-Text $a.InterfaceDescription)) } }
  Add-Fact 'net.virtual_adapters' $virt 'ok' $src

  # Aliases and device IDs first, so a slow driver query below cannot leave wifi.events without them.
  foreach ($a in $wifi) {
    $alias = Get-AdapterAlias $a.InterfaceGuid
    if ($a.PnPDeviceID) { $Shared.wifiPnp[([string]$a.PnPDeviceID).ToUpperInvariant()] = $alias }
    $Shared.wifiGuids[([string]$a.InterfaceGuid).Trim('{', '}', ' ').ToUpperInvariant()] = $alias
    if ($a.InterfaceDescription) { $Shared.wifiDesc[(Limit-Text $a.InterfaceDescription)] = $alias }
  }
  $Shared.wifiListed = $true

  foreach ($a in $wifi) {
    $alias = Get-AdapterAlias $a.InterfaceGuid
    $guid = '{' + ([string]$a.InterfaceGuid).Trim('{', '}') + '}'
    $ver = $a.DriverVersionString; if (-not $ver) { $ver = $a.DriverVersion }
    $date = $a.DriverDate; if ($date -is [datetime]) { $date = (Format-Utc $date).Substring(0, 10) }
    Add-Value "wifi.adapter.model#$alias" $a.InterfaceDescription $src
    Add-Value "wifi.adapter.driver_version#$alias" $ver $src
    Add-Value "wifi.adapter.driver_date#$alias" $date $src
    Add-Value "wifi.adapter.driver_provider#$alias" $a.DriverProvider $src

    $psrc = 'cim:MSFT_NetAdapterPowerManagementSettingData'
    try {
      $pm = $a | Get-NetAdapterPowerManagement
      Add-Value "wifi.adapter.power_off_allowed#$alias" ([string]$pm.AllowComputerToTurnOffDevice) $psrc
    } catch { Add-Fact "wifi.adapter.power_off_allowed#$alias" $null (Get-FailState $_) $psrc 'send' }

    # The adapter's own registry key is found by its GUID.
    $cls = 'SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
    try {
      $key = $null
      foreach ($i in 0..199) {
        $p = '{0}\{1:d4}' -f $cls, $i
        try { if ([string](Read-Hklm $p 'NetCfgInstanceId') -eq $guid) { $key = $p; break } } catch { continue }
      }
      if ($key) { Add-RegNumber "wifi.adapter.pnp_capabilities#$alias" $key 'PnPCapabilities' }
      else { Add-Fact "wifi.adapter.pnp_capabilities#$alias" $null 'error' "reg:HKLM\$cls" 'send' $null 'key_not_found' }
    } catch { Add-Fact "wifi.adapter.pnp_capabilities#$alias" $null (Get-FailState $_) "reg:HKLM\$cls" 'send' }

    $asrc = 'cim:MSFT_NetAdapterAdvancedPropertySettingData'
    try {
      foreach ($s in @($a | Get-NetAdapterAdvancedProperty -AllProperties)) {
        $kw = Limit-Text $s.RegistryKeyword
        # NetworkAddress holds a changed MAC address, so it is never read out.
        if (-not $kw -or $kw -match 'NetworkAddress|MacAddress') { continue }
        $vals = New-Object System.Collections.ArrayList
        [void]$vals.Add('value=' + (Limit-Text (@($s.RegistryValue) -join ',')))
        if ($null -ne $s.DefaultRegistryValue -and "$($s.DefaultRegistryValue)" -ne '') { [void]$vals.Add('default=' + (Limit-Text (@($s.DefaultRegistryValue) -join ','))) }
        # Drivers can store anything under their own names, so only settings shown in the driver's
        # Advanced tab may be sent.
        $priv = 'local_only'
        if ($s.DisplayName -and ($kw -match '^\*[A-Za-z0-9]+$' -or $kw -match $AdvancedAllow)) { $priv = 'send' }
        Add-Fact "wifi.adapter.setting#$alias/$kw" $vals 'ok' $asrc $priv
      }
    } catch { Add-Fact "wifi.adapter.setting#$alias" $null (Get-FailState $_) $asrc 'send' }

    $bsrc = 'cim:MSFT_NetAdapterBindingSettingData'
    try {
      $f = New-Object System.Collections.ArrayList
      foreach ($b in @($a | Get-NetAdapterBinding -AllBindings)) { if ($b.Enabled -and $b.ComponentID -notlike 'ms_*') { [void]$f.Add((Limit-Text $b.ComponentID)) } }
      # Third-party components can name a company's VPN or security product, so this stays on the PC.
      Add-Fact "wifi.adapter.filters#$alias" $f 'ok' $bsrc 'local_only'
    } catch { Add-Fact "wifi.adapter.filters#$alias" $null (Get-FailState $_) $bsrc 'local_only' }
  }
}

$Collectors['wifi.events'] = {
  $wlan = 'Microsoft-Windows-WLAN-AutoConfig/Operational'
  $prov = 'Microsoft-Windows-WLAN-AutoConfig'
  $fields = {
    param($d)
    $o = [ordered]@{}
    $g = [string]$d.Named['InterfaceGuid']; if (-not $g) { $g = [string]$d.Named['DeviceGuid'] }
    if ($g) {
      $key = $g.Trim('{', '}', ' ').ToUpperInvariant()
      # Wi-Fi Direct and other virtual interfaces also write these events. Once the real adapters are
      # known, only their events count.
      if ($Shared.wifiListed -and -not $Shared.wifiGuids.ContainsKey($key)) { $Shared.excluded = 1 + [int]$Shared.excluded; return $null }
      $o.InterfaceGuid = Get-AdapterAlias $g
    }
    if ($d.Named['SSID']) { $o.SSID = Get-Alias2 'network' $d.Named['SSID'] }
    foreach ($n in 'ReasonCode', 'PHYType', 'Dot11StatusCode', 'RSSI') { if ($d.Named[$n]) { $o[$n] = Limit-Text $d.Named[$n] } }
    $o
  }
  Add-EventGroup 'wifi.connected' $wlan $prov 8001 'replace' $fields
  Add-EventGroup 'wifi.connect_failed' $wlan $prov 8002 'replace' $fields
  Add-EventGroup 'wifi.disconnected' $wlan $prov 8003 'replace' $fields
  # 11004 and 11005 are normal; 11006 is a security failure. 11002 is a failed association.
  foreach ($n in 11002, 11004, 11005, 11006) { Add-EventGroup "wifi.security_event#$n" $wlan $prov $n 'replace' $fields }
  Add-Fact 'wifi.excluded_other_interface' ([long]$Shared.excluded) 'ok' 'api:EventLogReader' 'send'
  # Windows' own "limited connectivity, trying to recover" is in the System log, not the Operational one.
  Add-EventGroup 'wifi.limited_connectivity' 'System' $prov 4003 'replace' $fields
  # The adapter is resetting itself. AdapterName is a model name, shown as the adapter's alias when it matches.
  Add-EventGroup 'wifi.adapter_reset' 'System' 'Microsoft-Windows-NDIS' 10400 'replace' {
    param($d)
    $o = [ordered]@{}
    $n = Limit-Text $d.Named['AdapterName']
    if ($n) { if ($Shared.wifiListed -and -not $Shared.wifiDesc.ContainsKey($n)) { return $null }; if ($Shared.wifiDesc.ContainsKey($n)) { $o.AdapterName = $Shared.wifiDesc[$n] } }
    foreach ($f in 'ResetReason', 'ResetCount') { if ($d.Named[$f]) { $o[$f] = Limit-Text $d.Named[$f] } }
    $o
  }

  if ($Shared.wifiListed) {
    Add-EventGroup 'wifi.driver_installed' 'Microsoft-Windows-Kernel-PnP/Configuration' 'Microsoft-Windows-Kernel-PnP' 400 'replace' {
      param($d)
      $dev = ([string]$d.Named['DeviceInstanceId']).ToUpperInvariant()
      if (-not $dev -or -not $Shared.wifiPnp.ContainsKey($dev)) { return $null }
      $o = [ordered]@{ Adapter = $Shared.wifiPnp[$dev] }
      foreach ($n in 'DriverVersion', 'DriverDate') { if ($d.Named[$n]) { $o[$n] = Limit-Text $d.Named[$n] } }
      $o
    }
  } else { Add-Fact 'wifi.driver_installed' $null 'error' 'event:Microsoft-Windows-Kernel-PnP/400' 'replace' $null 'adapter_list_missing' }
}

$Collectors['net.context'] = {
  $kp = 'Microsoft-Windows-Kernel-Power'
  Add-EventGroup 'power.wake' 'System' 'Microsoft-Windows-Power-Troubleshooter' 1 'send' {
    param($d) Select-Fields $d 'SleepTime', 'WakeTime'
  }
  Add-EventGroup 'power.sleep' 'System' $kp 42
  Add-EventGroup 'power.resume' 'System' $kp 107
  Add-EventGroup 'power.standby_enter' 'System' $kp 506
  Add-EventGroup 'power.standby_exit' 'System' $kp 507
  Add-EventGroup 'net.dhcp_problem' 'Microsoft-Windows-Dhcp-Client/Admin' 'Microsoft-Windows-Dhcp-Client' 1001, 1002, 1003
  Add-EventGroup 'net.dns_timeout' 'System' 'Microsoft-Windows-DNS-Client' 1014

  foreach ($s in 'WlanSvc', 'Dhcp', 'Dnscache', 'NlaSvc') { Add-RegNumber "svc.start#$s" "SYSTEM\CurrentControlSet\Services\$s" 'Start' }

  # Wireless adapter power saving in the active plan. A plan only stores what differs from its default.
  $sub = '19cbb8fa-5279-450e-9fac-8a3d5fedd0c1'; $set = '12bbebe6-58d6-4636-95bb-3217ef867c1a'
  $root = 'SYSTEM\CurrentControlSet\Control\Power'
  foreach ($m in 'ac', 'dc') {
    $id = "wifi.power_plan_saving#$m"; $name = $m.ToUpperInvariant() + 'SettingIndex'
    $src = "reg:HKLM\$root\User\PowerSchemes\<active>\$sub\$set\$name"
    try {
      $policy = 'none'
      $v = Read-Hklm "SOFTWARE\Policies\Microsoft\Power\PowerSettings\$set" $name
      if ($null -ne $v) { $policy = 'set' }
      else {
        $plan = [string](Read-Hklm "$root\User\PowerSchemes" 'ActivePowerScheme')
        if ($plan) {
          $v = Read-Hklm "$root\User\PowerSchemes\$plan\$sub\$set" $name
          if ($null -eq $v) { $v = Read-Hklm "$root\PowerSettings\$sub\$set\DefaultPowerSchemeValues\$plan" $name }
        }
      }
      if ($null -eq $v) { Add-Fact $id $null 'unsupported' $src 'send' $null 'no_value_for_plan' $policy }
      else { Add-Fact $id ([long]$v) 'ok' $src 'send' $null $null $policy }
    } catch { Add-Fact $id $null (Get-FailState $_) $src 'send' }
  }
}

# What an NVIDIA card says about slowing itself down, at the moment of the scan. Read through nvidia-smi, which
# ships with the driver. This is one snapshot, not a history; the rule says so. Other makes are "unsupported".
$Collectors['gpu.throttle'] = {
  $src = 'api:nvidia-smi'
  $smi = $null
  foreach ($c in @((Join-Path $WinDir 'System32\nvidia-smi.exe'), (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe'))) {
    if ($c -and (Test-Path -LiteralPath $c)) { $smi = $c; break }
  }
  if ($null -eq $smi) { Add-Fact 'gpu.throttle#nvidia-1' $null 'unsupported' $src 'send' $null 'no_nvidia_smi'; return }
  # Newer drivers call the fields clocks_event_reasons, older ones clocks_throttle_reasons.
  $lines = $null
  foreach ($prefix in 'clocks_event_reasons', 'clocks_throttle_reasons') {
    $fields = ('index', "$prefix.gpu_idle", "$prefix.sw_power_cap", "$prefix.hw_thermal_slowdown", "$prefix.sw_thermal_slowdown", "$prefix.hw_power_brake_slowdown", "$prefix.applications_clocks_setting") -join ','
    $out = & $smi "--query-gpu=$fields" '--format=csv,noheader,nounits' 2>$null
    if ($LASTEXITCODE -eq 0 -and $out) { $lines = @($out); break }
  }
  if ($null -eq $lines) { Add-Fact 'gpu.throttle#nvidia-1' $null 'error' $src 'send' $null 'query_failed'; return }
  # One reason code for each column, in the order of the query above. Only an exact "Active" counts.
  $codes = 'idle', 'power_cap', 'thermal_hw', 'thermal_sw', 'power_brake', 'app_clocks'
  foreach ($line in $lines) {
    $col = @(([string]$line).Split(',') | ForEach-Object { $_.Trim() })
    if ($col.Count -ne 7 -or $col[0] -notmatch '^\d{1,2}$') { continue }
    $id = 'gpu.throttle#nvidia-' + ([int]$col[0] + 1)
    $answers = @($col[1..6] | Where-Object { $_ -eq 'Active' -or $_ -eq 'Not Active' })
    if ($answers.Count -eq 0) { Add-Fact $id $null 'unsupported' $src 'send' $null 'not_reported'; continue }
    $active = New-Object Collections.ArrayList
    for ($i = 0; $i -lt 6; $i++) { if ($col[$i + 1] -eq 'Active') { [void]$active.Add($codes[$i]) } }
    Add-Fact $id ([string[]]$active.ToArray()) 'ok' $src 'send' (Format-Utc ([datetime]::UtcNow))
  }
}

# ---------------------------------------------------------------------------------------------
# Main part
# ---------------------------------------------------------------------------------------------

# A small JSON writer. ConvertTo-Json in 5.1 wraps some lists as {"value":[],"Count":0} and cuts deep values.
# Everything outside plain ASCII is escaped, so the console's code page cannot damage it.
function ConvertTo-FactJson($V) {
  $sb = New-Object Text.StringBuilder
  Write-JsonValue $sb $V
  $sb.ToString()
}
function Write-JsonValue([Text.StringBuilder]$Sb, $V) {
  if ($null -eq $V) { [void]$Sb.Append('null') }
  elseif ($V -is [bool]) { [void]$Sb.Append($(if ($V) { 'true' } else { 'false' })) }
  elseif ($V -is [string]) {
    [void]$Sb.Append('"')
    for ($i = 0; $i -lt $V.Length; $i++) {
      $c = $V[$i]; $n = [int]$c
      if ($n -eq 34) { [void]$Sb.Append('\"') }
      elseif ($n -eq 92) { [void]$Sb.Append('\\') }
      elseif ($n -ge 32 -and $n -lt 127) { [void]$Sb.Append($c) }
      elseif ([char]::IsHighSurrogate($c) -and $i + 1 -lt $V.Length -and [char]::IsLowSurrogate($V[$i + 1])) {
        [void]$Sb.Append(('\u{0:x4}\u{1:x4}' -f $n, [int]$V[$i + 1])); $i++
      }
      elseif ([char]::IsSurrogate($c)) { [void]$Sb.Append('\ufffd') }
      else { [void]$Sb.Append(('\u{0:x4}' -f $n)) }
    }
    [void]$Sb.Append('"')
  }
  elseif ($V -is [Collections.IDictionary]) {
    [void]$Sb.Append('{'); $first = $true
    foreach ($k in @($V.Keys)) {
      if (-not $first) { [void]$Sb.Append(',') }; $first = $false
      Write-JsonValue $Sb ([string]$k); [void]$Sb.Append(':'); Write-JsonValue $Sb $V[$k]
    }
    [void]$Sb.Append('}')
  }
  elseif ($V -is [Collections.IEnumerable]) {
    [void]$Sb.Append('['); $first = $true
    foreach ($x in $V) { if (-not $first) { [void]$Sb.Append(',') }; $first = $false; Write-JsonValue $Sb $x }
    [void]$Sb.Append(']')
  }
  elseif ($V -is [int] -or $V -is [long] -or $V -is [uint32] -or $V -is [uint16] -or $V -is [byte]) {
    [void]$Sb.Append(([long]$V).ToString([Globalization.CultureInfo]::InvariantCulture))
  }
  else { Write-JsonValue $Sb ([string]$V) }
}

function Test-Elevated {
  try { (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
  catch { $false }
}

if ($OutFile) {
  $OutFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
  if (Test-Path -LiteralPath $OutFile) { throw "The file already exists and was left alone: $OutFile" }
}

if ($OutFile) {
  if (-not $AliasFile) { $AliasFile = [IO.Path]::ChangeExtension($OutFile, $null).TrimEnd('.') + '.aliases.json' }
  if (Test-Path -LiteralPath $AliasFile) { throw "The alias file already exists and was left alone: $AliasFile" }
}

$now = [datetime]::UtcNow
$utc = "yyyy-MM-dd'T'HH:mm:ss'Z'"
$inv = [Globalization.CultureInfo]::InvariantCulture
$shared = [hashtable]::Synchronized(@{
  aliases = [hashtable]::Synchronized(@{}); map = [hashtable]::Synchronized(@{}); counts = [hashtable]::Synchronized(@{})
  wifiPnp = [hashtable]::Synchronized(@{}); wifiGuids = [hashtable]::Synchronized(@{}); wifiDesc = [hashtable]::Synchronized(@{}); wifiListed = $false; excluded = 0
})
$facts = New-Object Collections.ArrayList
$status = New-Object Collections.ArrayList
# The facts each collector is meant to write. A trailing * matches the rest of the name. When a collector
# fails or times out, these are what was not checked.
$Owns = @{
  'system' = @('sys.*', 'disk.system_free_gb')
  'logs' = @('log.oldest#*')
  'crash.events' = @('crash.unclean_restart', 'crash.bugcheck', 'crash.suspected_driver', 'crash.dump_problem', 'hw.thermal_shutdown', 'crash.unexpected_shutdown', 'crash.planned_shutdown', 'crash.dump_setup_failed', 'crash.dump_write_failed', 'hw.whea#*', 'gpu.timeout', 'gpu.driver_event#*', 'app.crash', 'app.hang', 'cpu.firmware_limited', 'disk.event#*', 'update.install_failed', 'mem.low_virtual')
  'errors.recurring' = @('errors.recurring')
  'crash.files' = @('crash.dump_count', 'crash.dump#*', 'crash.full_dump_present', 'gpu.live_report_count')
  'startup' = @('startup.entry#*')
  'devices' = @('device.inventory')
  'defender' = @('defender.exclusions')
  'reliability' = @('reliability.records')
  'crash.config' = @('crash.config.*', 'gpu.config.*', 'driver.verifier.drivers')
  'memory' = @('ram.*')
  'battery' = @('battery.*')
  'storage' = @('disk.health#*', 'disk.wear#*', 'disk.media_errors#*')
  'boot' = @('boot.time')
  'wifi.adapters' = @('wifi.adapter_count', 'wifi.adapter.*', 'net.virtual_adapters')
  'wifi.events' = @('wifi.connected', 'wifi.connect_failed', 'wifi.disconnected', 'wifi.security_event#*', 'wifi.excluded_other_interface', 'wifi.limited_connectivity', 'wifi.adapter_reset', 'wifi.driver_installed')
  'gpu.throttle' = @('gpu.throttle#*')
  'net.context' = @('power.*', 'net.dhcp_problem', 'net.dns_timeout', 'svc.start#*', 'wifi.power_plan_saving#*')
}

$overall = [Diagnostics.Stopwatch]::StartNew()
$cancelled = $false
foreach ($id in $Collectors.Keys) {
  if (-not $cancelled -and $CancelFile -and (Test-Path -LiteralPath $CancelFile)) { $cancelled = $true }
  if ($cancelled) {
    [void]$status.Add([ordered]@{ id = $id; state = 'cancelled'; ms = 0; note = 'stopped by the user before it started'; owns = $Owns[$id] })
    continue
  }
  $left = $TotalBudgetSeconds - $overall.Elapsed.TotalSeconds
  if ($left -lt 2) {
    # Out of time: not started at all, so everything it owns is "not measured", never "fine".
    [void]$status.Add([ordered]@{ id = $id; state = 'skipped'; ms = 0; note = 'total time budget used up'; owns = $Owns[$id] })
    continue
  }
  # Each collector has its own list, so one that was stopped cannot add facts to a finished report.
  $sink = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList))
  $watch = [Diagnostics.Stopwatch]::StartNew()
  $state = 'ok'; $note = $null
  $rs = [runspacefactory]::CreateRunspace()
  $rs.Open()
  foreach ($kv in @{ Sink = $sink; Shared = $shared; Since = $now.AddDays(-$Days); Now = $now; WinDir = $(if ($env:SystemRoot) { $env:SystemRoot } else { 'C:\Windows' }) }.GetEnumerator()) { $rs.SessionStateProxy.SetVariable($kv.Key, $kv.Value) }
  $ps = [powershell]::Create()
  $ps.Runspace = $rs
  [void]$ps.AddScript($Common.ToString() + "`n" + $Collectors[$id].ToString())
  $run = $ps.BeginInvoke()
  # Waits in short slices so a cancel is noticed within a fifth of a second.
  $deadline = [datetime]::UtcNow.AddMilliseconds([int]([Math]::Min($CollectorTimeoutSeconds, $left) * 1000))
  $finished = $false
  while (-not $finished -and [datetime]::UtcNow -lt $deadline) {
    if ($run.AsyncWaitHandle.WaitOne(200)) { $finished = $true }
    elseif ($CancelFile -and (Test-Path -LiteralPath $CancelFile)) { $cancelled = $true; break }
  }
  if ($finished) {
    try { [void]$ps.EndInvoke($run) } catch { $state = 'error'; $note = $_.Exception.GetBaseException().GetType().Name }
    $ps.Dispose(); $rs.Dispose()
  } else {
    $state = $(if ($cancelled) { 'cancelled' } else { 'timeout' })
    # Not waited for: a stuck driver query may never return.
    [void]$ps.BeginStop($null, $null)
  }
  foreach ($f in $sink.ToArray()) { [void]$facts.Add($f) }
  [void]$status.Add([ordered]@{ id = $id; state = $state; ms = [long]$watch.ElapsedMilliseconds; note = $note; owns = $Owns[$id] })
}

$report = [ordered]@{
  format = 'pcopti.facts'; version = 1; synthetic = $false
  scan = [ordered]@{
    startedAt = $now.ToString($utc, $inv); finishedAt = [datetime]::UtcNow.ToString($utc, $inv); windowDays = $Days
    utcOffsetMinutes = [int][TimeZoneInfo]::Local.GetUtcOffset($now).TotalMinutes
    elevated = [bool](Test-Elevated); collectorVersion = $CollectorVersion; partial = $cancelled
  }
  collectors = $status; facts = $facts; aliases = @{}
}
$json = ConvertTo-FactJson $report
if ($OutFile) {
  # CreateNew fails if the file appeared in the meantime.
  $fs = New-Object IO.FileStream($OutFile, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
  try { $b = [Text.Encoding]::ASCII.GetBytes($json); $fs.Write($b, 0, $b.Length) } finally { $fs.Dispose() }
} else { [Console]::Out.WriteLine($json) }

# The real names, in their own file. Not written when the facts go to the screen.
if ($OutFile) {
  if (-not $AliasFile) { $AliasFile = [IO.Path]::ChangeExtension($OutFile, $null).TrimEnd('.') + '.aliases.json' }
  $AliasFile = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($AliasFile)
  $ajson = ConvertTo-FactJson ([ordered]@{ format = 'pcopti.aliases'; version = 1; doNotShare = $true; aliases = $shared.aliases })
  if (Test-Path -LiteralPath $AliasFile) { [Console]::Error.WriteLine("The alias file already exists and was left alone: $AliasFile") }
  else {
    $fs = New-Object IO.FileStream($AliasFile, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    try { $b = [Text.Encoding]::ASCII.GetBytes($ajson); $fs.Write($b, 0, $b.Length) } finally { $fs.Dispose() }
  }
}

# A collector that never answered may leave a thread that keeps Windows PowerShell 5.1 from exiting.
if (@($status | Where-Object { $_.state -in @('timeout', 'cancelled') }).Count -gt 0) { [Console]::Out.Flush(); [Environment]::Exit(0) }

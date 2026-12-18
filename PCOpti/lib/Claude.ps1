# Claude integration:
#   * Ask Claude to diagnose your health/network/benchmark results and propose fixes
#   * Review and run each fix only after you approve it (restore point first, undo logged)
#   * Send problems with PC-Opti itself to GitHub as an issue so Claude can fix the code
#
# Your Anthropic API key is stored encrypted with Windows DPAPI: only your Windows
# account on this PC can read it.

$script:ClaudeApi = 'https://api.anthropic.com/v1/messages'

function Set-PCOptiClaudeKey {
    param([Parameter(Mandatory)][securestring]$Key)
    ConvertFrom-SecureString -SecureString $Key | Set-Content -Path (Get-PCOptiPath 'claude-key.txt') -Encoding ASCII
}

function Test-PCOptiClaudeKey { return (Test-Path (Get-PCOptiPath 'claude-key.txt')) }

function Remove-PCOptiClaudeKey { Remove-Item (Get-PCOptiPath 'claude-key.txt') -Force -ErrorAction SilentlyContinue }

function Get-PCOptiClaudeKeyPlain {
    $file = Get-PCOptiPath 'claude-key.txt'
    if (-not (Test-Path $file)) { throw 'No Claude API key saved. Add one first (console.anthropic.com > API keys).' }
    $secure = Get-Content $file -Raw | ConvertTo-SecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}

# Exactly what gets sent to Claude. No files, usernames or personal data:
# hardware, settings, findings, benchmark numbers and recent PC-Opti errors.
function Get-PCOptiSystemSummary {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $cpu = Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Name) (driver $($_.DriverVersion))" })
    $ramGB = [math]::Round(((Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue | Measure-Object Capacity -Sum).Sum) / 1GB)
    $health = Read-PCOptiJson -Path (Get-PCOptiPath 'last-health.json') -Default @()
    $network = Read-PCOptiJson -Path (Get-PCOptiPath 'last-network.json') -Default $null
    $bench = @(Get-PCOptiBenchmark | Group-Object Game | ForEach-Object { $_.Group | Select-Object -Last 3 } |
        Select-Object Game, Label, AvgFps, Low1Fps, Low01Fps, Stutters, ActiveTweaks)
    $errorsFile = Get-PCOptiPath 'errors.log'
    $errors = if (Test-Path $errorsFile) { @(Get-Content $errorsFile -Tail 25) } else { @() }
    [pscustomobject]@{
        System = [pscustomobject]@{
            Windows = "$($os.Caption) build $($os.BuildNumber)"
            Cpu = $cpu.Name; Cores = $cpu.NumberOfCores; Threads = $cpu.NumberOfLogicalProcessors
            Gpus = $gpus; RamGB = $ramGB
            IsLaptop = [bool](Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
            PowerPlan = $(try { (Get-PCOptiActiveScheme).Name } catch { '' })
        }
        Tweaks = @(Get-PCOptiTweakStatus | Select-Object Id, Active)
        HealthFindings = @($health | Select-Object Status, Area, Check, Detail)
        NetworkFindings = $(if ($network) { @($network.Findings | Select-Object Status, Check, Detail) } else { @() })
        RecentBenchmarks = $bench
        FanPlan = $(try { Get-PCOptiFanPlanReport } catch { $null })
        RecentPCOptiErrors = $errors
    }
}

function Get-PCOptiClaudeTool {
    @{
        name = 'propose_fixes'
        description = 'Report a diagnosis of the gaming PC and a list of concrete, reversible fixes.'
        input_schema = @{
            type = 'object'
            required = @('summary', 'fixes')
            properties = @{
                summary = @{ type = 'string'; description = 'Plain-language diagnosis: what is most likely limiting performance, and what to expect from fixing it. 2-5 sentences.' }
                fixes = @{
                    type = 'array'
                    items = @{
                        type = 'object'
                        required = @('title', 'why', 'kind', 'risk', 'needs_restart')
                        properties = @{
                            title = @{ type = 'string' }
                            why = @{ type = 'string'; description = 'Why this helps and the honest expected gain.' }
                            kind = @{ type = 'string'; enum = @('pcopti_tweak', 'powershell', 'manual') }
                            tweak_id = @{ type = 'string'; description = 'For kind=pcopti_tweak: the tweak Id to apply.' }
                            command = @{ type = 'string'; description = 'For kind=powershell: a Windows PowerShell 5.1 command. Must be reversible.' }
                            undo = @{ type = 'string'; description = 'For kind=powershell: the command that exactly reverses it.' }
                            steps = @{ type = 'string'; description = 'For kind=manual: numbered steps the user follows (BIOS, hardware, driver installs).' }
                            risk = @{ type = 'string'; enum = @('low', 'medium', 'high') }
                            needs_restart = @{ type = 'boolean' }
                        }
                    }
                }
            }
        }
    }
}

function Invoke-PCOptiClaudeRequest {
    param([Parameter(Mandatory)][hashtable]$Body)
    $json = ConvertTo-Json -InputObject $Body -Depth 20
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $headers = @{ 'x-api-key' = (Get-PCOptiClaudeKeyPlain); 'anthropic-version' = '2023-06-01' }
    try {
        return (Invoke-RestMethod -Uri $script:ClaudeApi -Method Post -Headers $headers -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($json)))
    }
    catch {
        $msg = $_.Exception.Message
        if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $msg = $_.ErrorDetails.Message }
        Write-PCOptiLog "Claude request failed: $msg" -File 'errors.log'
        throw "Claude request failed: $msg"
    }
}

# Plain text answer from Claude.
function Invoke-PCOptiClaudeText {
    param([Parameter(Mandatory)][string]$System, [Parameter(Mandatory)][string]$Text, [int]$MaxTokens = 1500)
    $body = @{ model = (Get-PCOptiSetting).ClaudeModel; max_tokens = $MaxTokens; system = $System; messages = @(@{ role = 'user'; content = $Text }) }
    $resp = Invoke-PCOptiClaudeRequest -Body $body
    return ((@($resp.content) | Where-Object { $_.type -eq 'text' } | ForEach-Object { $_.text }) -join "`n").Trim()
}

function Invoke-PCOptiClaudeAnalysis {
    [CmdletBinding()]
    param([string]$Question = '')
    $settings = Get-PCOptiSetting
    $summary = Get-PCOptiSystemSummary
    $tweakIds = (Get-PCOptiTweak | ForEach-Object { "$($_.Id): $($_.Desc)" }) -join "`n"
    $system = @"
You are the diagnostic assistant inside PC-Opti, a Windows gaming optimizer. You receive a JSON summary of the user's PC: hardware, PC-Opti health and network findings, benchmark results and recent PC-Opti errors.
Find what is most likely limiting gaming performance and propose fixes, most impactful first.

Rules:
- Prefer kind=pcopti_tweak when one of these PC-Opti tweaks fits (use the exact Id):
$tweakIds
- kind=powershell commands must run in Windows PowerShell 5.1 as admin, be short, change one thing, and come with an exact undo command.
- Never propose turning off Microsoft Defender, the firewall, UAC, Windows Update, or Memory Integrity; never delete user files; never download or run scripts from the internet; never touch boot configuration.
- Use kind=manual for BIOS settings (XMP/EXPO, Resizable BAR), hardware changes, and driver installs.
- On RTX 20/30 cards, you may suggest PC-Opti's Frame gen tab (dlssg-to-fsr3 mod) as kind=manual for single-player games that support DLSS Frame Generation, always warning never to use it in online games with anti-cheat because it can get the account banned.
- Be honest: if a fix gives little or no FPS, say so. Do not propose placebo tweaks.
- If PC-Opti errors show a bug in PC-Opti itself, say so in the summary.
"@
    $userText = "PC summary (JSON):`n" + (ConvertTo-Json -InputObject $summary -Depth 6)
    if ($Question) { $userText += "`n`nThe user asks: $Question" }

    $body = @{
        model = $settings.ClaudeModel
        max_tokens = 4096
        system = $system
        tools = @(Get-PCOptiClaudeTool)
        tool_choice = @{ type = 'tool'; name = 'propose_fixes' }
        messages = @(@{ role = 'user'; content = $userText })
    }
    $resp = Invoke-PCOptiClaudeRequest -Body $body
    $tool = $resp.content | Where-Object { $_.type -eq 'tool_use' } | Select-Object -First 1
    if (-not $tool) { throw 'Claude did not return any fixes.' }
    $i = 0
    $fixes = @(foreach ($f in @($tool.input.fixes)) {
        $i++
        $blocked = if ($f.kind -eq 'powershell') { Test-PCOptiFixCommand -Command $f.command } else { $null }
        [pscustomobject]@{
            Number = $i; Title = $f.title; Why = $f.why; Kind = $f.kind; Risk = $f.risk; NeedsRestart = [bool]$f.needs_restart
            TweakId = $f.tweak_id; Command = $f.command; Undo = $f.undo; Steps = $f.steps; Blocked = $blocked
        }
    })
    $result = [pscustomobject]@{ Summary = $tool.input.summary; Fixes = $fixes; Model = $resp.model; When = (Get-Date).ToString('s') }
    Write-PCOptiJson -Path (Get-PCOptiPath 'claude-last.json') -InputObject $result
    Write-PCOptiLog "Claude analysis: $($fixes.Count) fixes proposed"
    return $result
}

# Second line of defence (you approve every fix first). Returns a reason if a
# command looks dangerous, otherwise $null.
function Test-PCOptiFixCommand {
    param([AllowEmptyString()][string]$Command)
    if ([string]::IsNullOrWhiteSpace($Command)) { return 'No command given.' }
    $rules = [ordered]@{
        'Turns off Microsoft Defender'       = 'Set-MpPreference[^\n]*-Disable|DisableAntiSpyware|DisableRealtimeMonitoring|Windows Defender\\'
        'Turns off the firewall'             = 'advfirewall[^\n]*state\s+off|Set-NetFirewallProfile[^\n]*-Enabled\s+(False|\$false|0)'
        'Turns off UAC'                      = 'EnableLUA'
        'Turns off Windows Update'           = 'wuauserv|UsoSvc|WaaSMedicSvc|NoAutoUpdate|WindowsUpdate\\AU'
        'Touches disks or partitions'        = 'Format-Volume|\bformat\s+[a-z]:|diskpart|Clear-Disk|Initialize-Disk|Remove-Partition|cipher\s+/w'
        'Changes boot configuration'         = '\bbcdedit\b'
        'Deletes restore points or backups'  = 'vssadmin[^\n]*delete|shadowcopy[^\n]*delete|Disable-ComputerRestore'
        'Downloads or runs code from the web' = 'Invoke-Expression|\biex\b|DownloadString|DownloadFile|Invoke-WebRequest|\biwr\b|\bcurl\b|\bwget\b|Start-BitsTransfer|Invoke-RestMethod|\birm\b'
        'Deletes registry hives or keys'     = 'Remove-Item\b[^\n]*HK(LM|CU|CR|U):|reg(\.exe)?\s+delete'
        'Turns off Memory Integrity'         = 'HypervisorEnforcedCodeIntegrity|DeviceGuard'
    }
    foreach ($k in $rules.Keys) { if ($Command -match $rules[$k]) { return $k } }
    if ($Command -match 'Remove-Item\b|\brm\b|\bdel\b|\brd\b|rmdir' -and $Command -notmatch '\\Temp\\|\$env:TEMP') { return 'Deletes files outside the temp folders' }
    return $null
}

function Invoke-PCOptiPowerShell {
    param([Parameter(Mandatory)][string]$Command)
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("`$ErrorActionPreference='Stop'; $Command"))
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand $enc 2>&1 | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out.Trim() }
}

# Runs one approved fix. Call only after the user has said yes to this fix.
function Invoke-PCOptiFix {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Fix)
    switch ($Fix.Kind) {
        'manual' { return [pscustomobject]@{ Ok = $true; Output = "Manual steps:`n$($Fix.Steps)" } }
        'pcopti_tweak' {
            $r = Invoke-PCOptiTweak -Id $Fix.TweakId
            if (-not $r) { return [pscustomobject]@{ Ok = $false; Output = "Unknown PC-Opti tweak '$($Fix.TweakId)'." } }
            return [pscustomobject]@{ Ok = ($r.Result -eq 'Applied'); Output = "$($r.Result): $($r.Message)" }
        }
        'powershell' {
            $why = Test-PCOptiFixCommand -Command $Fix.Command
            if ($why) { return [pscustomobject]@{ Ok = $false; Output = "Refused: $why. Do this yourself only if you're sure." } }
            $rp = New-PCOptiRestorePoint -Description "PCOpti - before: $($Fix.Title)"
            $r = Invoke-PCOptiPowerShell -Command $Fix.Command
            $log = @(@(Read-PCOptiJson -Path (Get-PCOptiPath 'fixes.json') -Default @()) | Where-Object { $_ })
            $log += [pscustomobject]@{ When = (Get-Date).ToString('s'); Title = $Fix.Title; Command = $Fix.Command; Undo = $Fix.Undo; ExitCode = $r.ExitCode; Undone = $false }
            Write-PCOptiJson -Path (Get-PCOptiPath 'fixes.json') -InputObject @($log)
            Write-PCOptiLog "fix '$($Fix.Title)' exit $($r.ExitCode)"
            $note = if ($rp.Ok) { '' } else { "`n(Warning: $($rp.Message))" }
            return [pscustomobject]@{ Ok = ($r.ExitCode -eq 0); Output = $r.Output + $note }
        }
        default { return [pscustomobject]@{ Ok = $false; Output = "Unknown fix type '$($Fix.Kind)'." } }
    }
}

# Runs every fix Claude proposed that PC-Opti can apply itself (skips manual and
# blocked ones). Call only after the user has approved the whole list.
function Invoke-PCOptiAllFixes {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Analysis)
    $rp = New-PCOptiRestorePoint -Description 'PCOpti - before Claude fixes'
    foreach ($f in @($Analysis.Fixes)) {
        if ($f.Kind -eq 'manual') { [pscustomobject]@{ Fix = $f.Title; Result = 'Needs you'; Output = $f.Steps }; continue }
        if ($f.Blocked) { [pscustomobject]@{ Fix = $f.Title; Result = 'Blocked'; Output = $f.Blocked }; continue }
        $r = Invoke-PCOptiFix -Fix $f
        [pscustomobject]@{ Fix = $f.Title; Result = $(if ($r.Ok) { 'Done' } else { 'Failed' }); Output = $r.Output }
    }
    if (-not $rp.Ok) { [pscustomobject]@{ Fix = 'Restore point'; Result = 'Warning'; Output = $rp.Message } }
}

function Get-PCOptiFixHistory { , @(@(Read-PCOptiJson -Path (Get-PCOptiPath 'fixes.json') -Default @()) | Where-Object { $_ }) }

# Runs the saved undo command of the Nth applied fix (1 = oldest).
function Undo-PCOptiFix {
    param([Parameter(Mandatory)][int]$Number)
    $log = @(Get-PCOptiFixHistory)
    if ($Number -lt 1 -or $Number -gt $log.Count) { throw "No fix #$Number." }
    $f = $log[$Number - 1]
    if ($f.Undone) { return [pscustomobject]@{ Ok = $true; Output = 'Already undone.' } }
    if (-not $f.Undo) { return [pscustomobject]@{ Ok = $false; Output = 'This fix has no undo command. Use System Restore.' } }
    $why = Test-PCOptiFixCommand -Command $f.Undo
    if ($why) { return [pscustomobject]@{ Ok = $false; Output = "Refused undo: $why. Use System Restore instead." } }
    $r = Invoke-PCOptiPowerShell -Command $f.Undo
    if ($r.ExitCode -eq 0) { $f.Undone = $true; Write-PCOptiJson -Path (Get-PCOptiPath 'fixes.json') -InputObject @($log) }
    return [pscustomobject]@{ Ok = ($r.ExitCode -eq 0); Output = $r.Output }
}

# Copies the summary so it can be pasted into the Claude app instead of using an API key.
function Copy-PCOptiSummary {
    $text = "Here is my gaming PC's PC-Opti report. What is limiting performance and how do I fix it?`n`n" + (ConvertTo-Json -InputObject (Get-PCOptiSystemSummary) -Depth 6)
    Set-Clipboard -Value $text
    return $text.Length
}

# Opens a pre-filled GitHub issue on the PC-Opti repo for a bug in the tool. You
# review it in the browser before submitting. With the Claude GitHub app installed
# on the repo, the @claude mention asks Claude to investigate and open a fix PR.
function New-PCOptiGitHubIssue {
    param([Parameter(Mandatory)][string]$Title, [string]$Description = '', [switch]$MentionClaude, [switch]$NoOpen)
    $repo = (Get-PCOptiSetting).GitHubRepo
    $errorsFile = Get-PCOptiPath 'errors.log'
    $errors = if (Test-Path $errorsFile) { (Get-Content $errorsFile -Tail 30) -join "`n" } else { '(none)' }
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
    $body = @"
$Description

**Recent PC-Opti errors**
``````
$errors
``````

**System:** $($os.Caption) build $($os.BuildNumber), PowerShell $($PSVersionTable.PSVersion)
"@
    if ($MentionClaude) { $body = "@claude please investigate this bug in PC-Opti and open a pull request with a fix.`n`n" + $body }
    if ($body.Length -gt 6000) { $body = $body.Substring(0, 6000) + "`n...(truncated)" }
    $url = "https://github.com/$repo/issues/new?title=$([uri]::EscapeDataString($Title))&body=$([uri]::EscapeDataString($body))"
    if (-not $NoOpen) { Start-Process $url }
    return $url
}

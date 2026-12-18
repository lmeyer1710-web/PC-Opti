# Connection quality: adapter type, ping/jitter/loss, DNS speed. Optional DNS switch (reversible).

$script:DnsPairs = [ordered]@{
    '1.1.1.1'      = @('1.1.1.1', '1.0.0.1')          # Cloudflare
    '8.8.8.8'      = @('8.8.8.8', '8.8.4.4')          # Google
    '9.9.9.9'      = @('9.9.9.9', '149.112.112.112')  # Quad9
}
$script:DnsTestDomains = @('steampowered.com', 'epicgames.com', 'riotgames.com', 'ea.com', 'discord.com', 'twitch.tv', 'xbox.com', 'battle.net')

function Get-PCOptiPrimaryAdapter {
    $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
        Sort-Object { $_.RouteMetric + (Get-NetIPInterface -InterfaceIndex $_.InterfaceIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).InterfaceMetric } |
        Select-Object -First 1
    if (-not $route) { return $null }
    $a = Get-NetAdapter -InterfaceIndex $route.InterfaceIndex -ErrorAction SilentlyContinue
    if (-not $a) { return $null }
    $wifi = ($a.PhysicalMediaType -match '802\.11') -or ($a.InterfaceDescription -match 'Wi-?Fi|Wireless|WLAN')
    [pscustomobject]@{ Index = $a.ifIndex; Name = $a.Name; Description = $a.InterfaceDescription; IsWifi = $wifi; LinkSpeed = $a.LinkSpeed; Gateway = $route.NextHop; Guid = $a.InterfaceGuid }
}

function Measure-PCOptiPing {
    param([Parameter(Mandatory)][string]$Target, [int]$Count = 30, [int]$TimeoutMs = 1000)
    $ping = New-Object System.Net.NetworkInformation.Ping
    $times = New-Object System.Collections.Generic.List[double]
    $lost = 0
    for ($i = 0; $i -lt $Count; $i++) {
        try {
            $r = $ping.Send($Target, $TimeoutMs)
            if ($r.Status -eq 'Success') { $times.Add([double]$r.RoundtripTime) } else { $lost++ }
        }
        catch { $lost++ }
        Start-Sleep -Milliseconds 150
    }
    $ping.Dispose()
    $arr = [double[]]$times.ToArray()
    [pscustomobject]@{
        Target  = $Target
        AvgMs   = $(if ($arr.Count) { [math]::Round((Get-PCOptiMean -Values $arr), 1) } else { $null })
        MaxMs   = $(if ($arr.Count) { ($arr | Measure-Object -Maximum).Maximum } else { $null })
        JitterMs = [math]::Round((Get-PCOptiJitter -Values $arr), 1)
        LossPct = [math]::Round(100 * $lost / $Count, 1)
    }
}

function Measure-PCOptiDnsServer {
    param([Parameter(Mandatory)][string]$Server, [string[]]$Domains = $script:DnsTestDomains)
    $times = foreach ($d in $Domains) {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try { $null = Resolve-DnsName -Name $d -Server $Server -Type A -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop; $sw.Stop(); [double]$sw.ElapsedMilliseconds }
        catch { 1000.0 }
    }
    [pscustomobject]@{ Server = $Server; MedianMs = [math]::Round((Get-PCOptiPercentile -Values ([double[]]$times) -Percentile 50), 1) }
}

function Test-PCOptiNetwork {
    [CmdletBinding()]
    param([int]$PingCount = 30)
    $findings = @()
    $adapter = Get-PCOptiPrimaryAdapter
    if (-not $adapter) {
        return [pscustomobject]@{ Findings = @(New-PCOptiFinding 'Network' 'Connection' 'Problem' 'No internet connection found.'); Ping = @(); Dns = @(); Adapter = $null; Recommendation = $null }
    }
    if ($adapter.IsWifi) {
        $findings += New-PCOptiFinding 'Network' 'Connection type' 'Warn' "On Wi-Fi ($($adapter.Description), $($adapter.LinkSpeed))." 'An Ethernet cable gives lower, steadier ping. If you must use Wi-Fi, use the 5 or 6 GHz band and stay close to the router.'
    }
    else { $findings += New-PCOptiFinding 'Network' 'Connection type' 'OK' "Wired ($($adapter.Description), $($adapter.LinkSpeed))." }

    $pings = @()
    if ($adapter.Gateway -and $adapter.Gateway -ne '0.0.0.0') { $pings += Measure-PCOptiPing -Target $adapter.Gateway -Count $PingCount }
    $pings += Measure-PCOptiPing -Target '1.1.1.1' -Count $PingCount
    $pings += Measure-PCOptiPing -Target '8.8.8.8' -Count $PingCount

    $gw = $pings | Where-Object { $_.Target -eq $adapter.Gateway } | Select-Object -First 1
    if ($gw) {
        if ($gw.AvgMs -gt 5 -or $gw.JitterMs -gt 5 -or $gw.LossPct -gt 0) {
            $findings += New-PCOptiFinding 'Network' 'Home network (to router)' 'Warn' "Router: avg $($gw.AvgMs) ms, jitter $($gw.JitterMs) ms, loss $($gw.LossPct)%. That should be about 1-2 ms with no loss." `
                'The problem is inside your home: Wi-Fi interference, a busy network (downloads, streaming), or an old router. Try a cable, or pause other downloads.'
        }
        else { $findings += New-PCOptiFinding 'Network' 'Home network (to router)' 'OK' "Router: avg $($gw.AvgMs) ms, jitter $($gw.JitterMs) ms." }
    }
    $net = $pings | Where-Object { $_.Target -ne $adapter.Gateway }
    $worstLoss = ($net | Measure-Object LossPct -Maximum).Maximum
    $worstJitter = ($net | Measure-Object JitterMs -Maximum).Maximum
    $avg = [math]::Round((($net | Where-Object AvgMs | Measure-Object AvgMs -Average).Average), 1)
    if ($worstLoss -gt 1 -or $worstJitter -gt 10) {
        $findings += New-PCOptiFinding 'Network' 'Internet' 'Warn' "Avg $avg ms, jitter up to $worstJitter ms, loss up to $worstLoss%. This causes rubber-banding." 'If the home network looks fine, contact your internet provider; packet loss beyond the router is on their side.'
    }
    else { $findings += New-PCOptiFinding 'Network' 'Internet' 'OK' "Avg $avg ms, jitter $worstJitter ms, no meaningful loss." }

    # DNS
    $current = @((Get-DnsClientServerAddress -InterfaceIndex $adapter.Index -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses)
    $servers = @($current + @($script:DnsPairs.Keys)) | Where-Object { $_ } | Select-Object -Unique
    $dns = @(foreach ($s in $servers) { $r = Measure-PCOptiDnsServer -Server $s; $r | Add-Member Current ($current -contains $s); $r })
    $cur = $dns | Where-Object Current | Sort-Object MedianMs | Select-Object -First 1
    $best = $dns | Sort-Object MedianMs | Select-Object -First 1
    $rec = $null
    if ($cur -and $best -and -not $best.Current -and ($cur.MedianMs - $best.MedianMs) -ge 15) {
        $rec = $best.Server
        $findings += New-PCOptiFinding 'Network' 'DNS speed' 'Info' "Your DNS ($($cur.Server)) answers in $($cur.MedianMs) ms; $($best.Server) answers in $($best.MedianMs) ms." `
            'Switching DNS speeds up connecting and loading web pages, not in-game ping. Use "Switch DNS" to change it (reversible).'
    }
    elseif ($cur) { $findings += New-PCOptiFinding 'Network' 'DNS speed' 'OK' "Your DNS ($($cur.Server)) answers in $($cur.MedianMs) ms, close to the fastest tested." }

    $result = [pscustomobject]@{ Findings = $findings; Ping = $pings; Dns = $dns; Adapter = $adapter; Recommendation = $rec }
    Write-PCOptiJson -Path (Get-PCOptiPath 'last-network.json') -InputObject $result
    return $result
}

function Set-PCOptiDns {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Server)
    $adapter = Get-PCOptiPrimaryAdapter
    if (-not $adapter) { throw 'No active network adapter.' }
    $state = Read-PCOptiJson -Path (Get-PCOptiPath 'network-state.json') -Default $null
    if (-not $state) {
        $reg = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($adapter.Guid)" -ErrorAction SilentlyContinue
        $static = [string]$reg.NameServer
        $state = [pscustomobject]@{ Index = $adapter.Index; Name = $adapter.Name; WasDhcp = [string]::IsNullOrWhiteSpace($static); Servers = @($static -split '[,\s]+' | Where-Object { $_ }) }
        Write-PCOptiJson -Path (Get-PCOptiPath 'network-state.json') -InputObject $state
    }
    $pair = if ($script:DnsPairs.Contains($Server)) { $script:DnsPairs[$Server] } else { @($Server) }
    Set-DnsClientServerAddress -InterfaceIndex $adapter.Index -ServerAddresses $pair
    Clear-DnsClientCache
    Write-PCOptiLog "DNS on $($adapter.Name) set to $($pair -join ', ')"
    return $pair
}

function Undo-PCOptiDns {
    $file = Get-PCOptiPath 'network-state.json'
    $state = Read-PCOptiJson -Path $file -Default $null
    if (-not $state) { return 'Nothing to restore.' }
    if ($state.WasDhcp) { Set-DnsClientServerAddress -InterfaceIndex $state.Index -ResetServerAddresses }
    else { Set-DnsClientServerAddress -InterfaceIndex $state.Index -ServerAddresses @($state.Servers) }
    Clear-DnsClientCache
    Remove-Item $file -Force
    Write-PCOptiLog "DNS on $($state.Name) restored"
    return "DNS restored on $($state.Name)."
}

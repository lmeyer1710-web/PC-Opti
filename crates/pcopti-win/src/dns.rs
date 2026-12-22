//! Times DNS lookups and, only when asked, changes the DNS servers of the adapter that carries the internet.
//! The old setting is written to disk before anything changes, so it can be put back exactly. Needs administrator
//! rights to change; timing and reading do not.

use pcopti_core::dns::{self, DnsBackup, Timing, Verdict, ROUNDS, TEST_NAMES};
use pcopti_core::dns::valid_address;
use std::path::PathBuf;

fn backup_path() -> PathBuf {
    let base = std::env::var_os("APPDATA").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    base.join("PC-Opti").join("dns-backup.json")
}

/// The adapter that carries the default route and its DNS servers. `servers` is what Windows uses now (handed out by the
/// router or typed in); `typed` is only what a person typed in, and is empty when the router hands them out.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Current {
    pub index: u32,
    pub name: String,
    pub servers: Vec<String>,
    pub typed: Vec<String>,
}

const READ_SCRIPT: &str = r#"
$r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop | Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
$a = Get-NetAdapter -InterfaceIndex $r.ifIndex -ErrorAction Stop
$d = Get-DnsClientServerAddress -InterfaceIndex $r.ifIndex -AddressFamily IPv4 -ErrorAction Stop
$ns = (Get-ItemProperty -Path ("HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\" + $a.InterfaceGuid) -Name NameServer -ErrorAction SilentlyContinue).NameServer
$typed = @(([string]$ns) -split '[,\s]+' | Where-Object { $_ })
[pscustomobject]@{ index = [int]$r.ifIndex; name = [string]$a.Name; servers = @($d.ServerAddresses); typed = $typed } | ConvertTo-Json -Compress
"#;

pub fn read_current() -> Result<Current, String> {
    let out = crate::powershell::run(READ_SCRIPT)?;
    let v: serde_json::Value = serde_json::from_str(&out).map_err(|_| "Windows did not describe the network adapter.".to_string())?;
    let index = v["index"].as_u64().filter(|i| *i > 0).ok_or("No network adapter carries the internet right now.")? as u32;
    let name = v["name"].as_str().unwrap_or("").to_string();
    let list = |k: &str| -> Vec<String> {
        match &v[k] {
            serde_json::Value::Array(a) => a.iter().filter_map(|s| s.as_str()).filter(|s| valid_address(s)).map(String::from).collect(),
            serde_json::Value::String(s) if valid_address(s) => vec![s.clone()],
            _ => vec![],
        }
    };
    Ok(Current { index, name, servers: list("servers"), typed: list("typed") })
}

/// Times `ROUNDS` lookups of every test name against one server.
fn time_server(server: &str) -> Result<Vec<Option<f64>>, String> {
    if !valid_address(server) {
        return Err("Not a DNS server address.".into());
    }
    let names = TEST_NAMES.iter().map(|n| format!("'{n}'")).collect::<Vec<_>>().join(",");
    let script = format!(
        "$names=@({names}); $out=@(); for($i=0;$i -lt {ROUNDS};$i++){{ foreach($n in $names){{ $sw=[Diagnostics.Stopwatch]::StartNew(); \
         try {{ Resolve-DnsName -Name $n -Server '{server}' -Type A -DnsOnly -NoHostsFile -QuickTimeout -ErrorAction Stop | Out-Null; $out += $sw.Elapsed.TotalMilliseconds }} \
         catch {{ $out += $null }} }} }}; ConvertTo-Json -Compress -InputObject @($out)"
    );
    let out = crate::powershell::run(&script)?;
    let v: Vec<Option<f64>> = serde_json::from_str(&out).map_err(|_| "Could not read the lookup times.".to_string())?;
    Ok(v)
}

/// Times the current server and every candidate, and says whether one is clearly faster.
pub fn measure() -> Result<(Current, Verdict, Vec<Timing>), String> {
    let cur = read_current()?;
    let current_server = cur.servers.first().cloned().ok_or("This PC gets its DNS server automatically from the router, and Windows did not say which. Nothing to compare.")?;
    let current = time_server(&current_server)?;
    let mut tried = Vec::new();
    for (id, _, servers) in dns::CANDIDATES {
        tried.push(Timing { id: id.to_string(), ms: time_server(servers[0])? });
    }
    let verdict = dns::decide(&current, &tried);
    Ok((cur, verdict, tried))
}

fn save_backup(b: &DnsBackup) -> Result<(), String> {
    let p = backup_path();
    if let Some(dir) = p.parent() {
        std::fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    }
    let tmp = p.with_extension("json.tmp");
    std::fs::write(&tmp, serde_json::to_string_pretty(b).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, p).map_err(|e| e.to_string())
}

pub fn saved_backup() -> Option<DnsBackup> {
    let b: DnsBackup = serde_json::from_str(&std::fs::read_to_string(backup_path()).ok()?).ok()?;
    b.is_sound().then_some(b)
}

fn set_servers(index: u32, servers: &[String]) -> Result<(), String> {
    if index == 0 || servers.len() > 4 || !servers.iter().all(|s| valid_address(s)) {
        return Err("Refused: not a valid DNS setting.".into());
    }
    let script = if servers.is_empty() {
        format!("Set-DnsClientServerAddress -InterfaceIndex {index} -ResetServerAddresses -ErrorAction Stop")
    } else {
        let list = servers.iter().map(|s| format!("'{s}'")).collect::<Vec<_>>().join(",");
        format!("Set-DnsClientServerAddress -InterfaceIndex {index} -ServerAddresses @({list}) -ErrorAction Stop")
    };
    crate::powershell::run(&script).map(|_| ()).map_err(|e| format!("Windows did not change the DNS servers (this needs administrator rights): {e}"))
}

/// Switches to one of Lathe's own candidates, after saving the current setting. Refuses any other server list.
pub fn apply(candidate_id: &str) -> Result<(), String> {
    let (_, servers) = dns::candidate(candidate_id).ok_or("That is not a DNS server Lathe offers.")?;
    if saved_backup().is_some() {
        return Err("A saved DNS setting from an earlier change is still waiting. Put it back first.".into());
    }
    let cur = read_current()?;
    let backup = DnsBackup { interface_index: cur.index, interface_name: cur.name.clone(), servers: cur.typed.clone(), taken: crate::now_local() };
    if !backup.is_sound() {
        return Err("The current DNS setting could not be read safely, so nothing was changed.".into());
    }
    save_backup(&backup)?;
    let new: Vec<String> = servers.iter().map(|s| s.to_string()).collect();
    if let Err(e) = set_servers(cur.index, &new) {
        let _ = std::fs::remove_file(backup_path());
        return Err(e);
    }
    Ok(())
}

/// Puts the saved setting back (an empty list means automatic, from the router) and removes the backup. Uses only what the saved file says, after checking it.
pub fn restore() -> Result<(), String> {
    let b = saved_backup().ok_or("There is no saved DNS setting to put back.")?;
    set_servers(b.interface_index, &b.servers)?;
    let _ = std::fs::remove_file(backup_path());
    Ok(())
}

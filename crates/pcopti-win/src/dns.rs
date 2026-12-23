//! Times DNS lookups and, only when asked, changes the DNS servers of the adapter that carries the internet.
//! The old setting is written to disk before anything changes, so it can be put back exactly. Needs administrator
//! rights to change; timing and reading do not.

use pcopti_core::dns::{self, DnsBackup, Timing, Verdict, ROUNDS, TEST_NAMES};
use pcopti_core::dns::valid_address;
use std::path::PathBuf;

/// Kept under %ProgramData%, in a folder only administrators and SYSTEM can write, because restoring later writes
/// whatever this file says to the PC's DNS settings.
fn backup_dir() -> PathBuf {
    let base = std::env::var_os("ProgramData").map(PathBuf::from).unwrap_or_else(std::env::temp_dir);
    base.join("PC-Opti").join("dns")
}

fn backup_path() -> PathBuf {
    backup_dir().join("dns-backup.json")
}

/// Only SYSTEM and the Administrators group may own the folders that hold the saved setting: an owner can always
/// change the folder's permissions again, so a folder a standard user created first stays theirs.
pub(crate) fn trusted_owner(sid: &str) -> bool {
    matches!(sid.trim(), "S-1-5-18" | "S-1-5-32-544")
}

#[cfg(windows)]
fn owner_of(dir: &std::path::Path) -> Result<String, String> {
    let path = dir.to_string_lossy().replace('\'', "''");
    crate::powershell::run(&format!("(Get-Acl -LiteralPath '{path}').GetOwner([System.Security.Principal.SecurityIdentifier]).Value"))
        .map(|s| s.trim().to_string())
}

/// A junction or symbolic link would let an elevated `icacls` act on some other folder.
#[cfg(windows)]
fn is_reparse_point(p: &std::path::Path) -> bool {
    use std::os::windows::fs::MetadataExt;
    std::fs::symlink_metadata(p).map(|m| m.file_attributes() & 0x400 != 0).unwrap_or(false)
}

/// True when the saved file exists and is owned by SYSTEM or Administrators. A file a standard user planted stays
/// theirs to rewrite even inside a locked folder, so it is never trusted (Windows only; always true elsewhere).
fn backup_file_trusted() -> bool {
    #[cfg(windows)]
    {
        let f = backup_path();
        return f.exists() && !is_reparse_point(&f) && owner_of(&f).map(|sid| trusted_owner(&sid)).unwrap_or(false);
    }
    #[cfg(not(windows))]
    true
}

/// Refuses unless the saved-setting folder and its parent are owned by SYSTEM or Administrators.
fn verify_dir_owner() -> Result<(), String> {
    #[cfg(windows)]
    {
        let dir = backup_dir();
        for d in [dir.parent().map(|p| p.to_path_buf()).unwrap_or_else(|| dir.clone()), dir] {
            if is_reparse_point(&d) {
                return Err("The folder that holds the saved DNS setting is a link to somewhere else, so Lathe will not use it and changed nothing.".into());
            }
            match owner_of(&d) {
                Ok(sid) if trusted_owner(&sid) => {}
                _ => return Err("The folder that holds the saved DNS setting is not owned by Windows or an administrator, so Lathe will not trust it and changed nothing.".into()),
            }
        }
    }
    Ok(())
}

/// Creates the folders, takes ownership for Administrators, removes write access for everyone else and checks the
/// owner afterwards (Windows only). A standard user can create `C:\ProgramData\PC-Opti` first; this refuses to use it unless it can be taken over.
fn secure_dir() -> Result<(), String> {
    let dir = backup_dir();
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        let fail = || "Could not lock the folder that holds the saved DNS setting, so nothing was changed.".to_string();
        let parent = dir.parent().map(|p| p.to_path_buf()).unwrap_or_else(|| dir.clone());
        if is_reparse_point(&parent) || is_reparse_point(&dir) {
            return Err("The folder that holds the saved DNS setting is a link to somewhere else, so Lathe will not use it and changed nothing.".into());
        }
        for (d, tree) in [(&parent, false), (&dir, true)] {
            let run = |args: &[&str]| -> Result<bool, String> {
                std::process::Command::new("icacls.exe").arg(d).args(args).creation_flags(0x0800_0000).output().map(|o| o.status.success()).map_err(|e| e.to_string())
            };
            if !run(&["/setowner", "*S-1-5-32-544"]).map_err(|_| fail())? {
                return Err(fail());
            }
            let (full, rx) = if tree { ("(OI)(CI)F", "(OI)(CI)RX") } else { ("F", "RX") };
            let (sys, adm, usr) = (format!("*S-1-5-18:{full}"), format!("*S-1-5-32-544:{full}"), format!("*S-1-5-32-545:{rx}"));
            if !run(&["/inheritance:r", "/grant:r", &sys, "/grant:r", &adm, "/grant:r", &usr]).map_err(|_| fail())? {
                return Err(fail());
            }
        }
    }
    verify_dir_owner()?;
    // A backup file that is not Lathe's own (a standard user can plant one before the folder is locked) is deleted, never used.
    if backup_path().exists() && !backup_file_trusted() {
        std::fs::remove_file(backup_path()).map_err(|_| "Could not remove a saved DNS file that Lathe did not write, so nothing was changed.".to_string())?;
    }
    Ok(())
}

/// The adapter that carries the default route and its DNS servers. `servers` is what Windows uses now (handed out by the
/// router or typed in); `typed` is only what a person typed in, and is empty when the router hands them out.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Current {
    pub index: u32,
    pub name: String,
    pub guid: String,
    /// Why Lathe will not change DNS on this PC, if so.
    pub blocker: Option<&'static str>,
    pub servers: Vec<String>,
    pub typed: Vec<String>,
}

const READ_SCRIPT: &str = r#"
$r = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop | Sort-Object { $_.RouteMetric + $_.InterfaceMetric } | Select-Object -First 1
$a = Get-NetAdapter -InterfaceIndex $r.ifIndex -ErrorAction Stop
$d = Get-DnsClientServerAddress -InterfaceIndex $r.ifIndex -AddressFamily IPv4 -ErrorAction Stop
$ns = (Get-ItemProperty -Path ("HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\" + $a.InterfaceGuid) -Name NameServer -ErrorAction SilentlyContinue).NameServer
$typed = @(([string]$ns) -split '[,\s]+' | Where-Object { $_ })
$dom = $false; try { $dom = [bool](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).PartOfDomain } catch { $dom = $true }
$vpn = $false; try { $vpn = [bool](@(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' -and $_.InterfaceDescription -match 'VPN|TAP-Windows|WireGuard|Wintun|Tailscale|OpenVPN|ZeroTier|AnyConnect|Fortinet|Juniper|PANGP|GlobalProtect|NordLynx|Proton' }).Count) } catch { $vpn = $true }
$suf = ''; try { $suf = [string](Get-DnsClient -InterfaceIndex $r.ifIndex -ErrorAction Stop).ConnectionSpecificSuffix } catch { $suf = 'unknown' }
[pscustomobject]@{ index = [int]$r.ifIndex; name = [string]$a.Name; guid = [string]$a.InterfaceGuid; servers = @($d.ServerAddresses); typed = $typed; domain = $dom; vpn = $vpn; suffix = $suf } | ConvertTo-Json -Compress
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
    let guid = v["guid"].as_str().unwrap_or("").to_string();
    let blocker = dns::blocker(v["domain"].as_bool().unwrap_or(true), v["vpn"].as_bool().unwrap_or(true), v["suffix"].as_str().unwrap_or("unknown"));
    Ok(Current { index, name, guid, blocker, servers: list("servers"), typed: list("typed") })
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
    if let Some(why) = cur.blocker {
        return Err(why.into());
    }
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
    let tmp = p.with_extension("json.tmp");
    std::fs::write(&tmp, serde_json::to_string_pretty(b).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, p).map_err(|e| e.to_string())
}

/// The name and GUID of the adapter Windows now has at an index.
fn adapter_at(index: u32) -> Result<(String, String), String> {
    let out = crate::powershell::run(&format!("$a = Get-NetAdapter -InterfaceIndex {index} -ErrorAction Stop; [pscustomobject]@{{ name = [string]$a.Name; guid = [string]$a.InterfaceGuid }} | ConvertTo-Json -Compress"))
        .map_err(|_| "That network adapter is not there any more, so nothing was changed.".to_string())?;
    let v: serde_json::Value = serde_json::from_str(&out).map_err(|_| "Windows did not describe the network adapter.".to_string())?;
    Ok((v["name"].as_str().unwrap_or("").to_string(), v["guid"].as_str().unwrap_or("").to_string()))
}

pub fn saved_backup() -> Option<DnsBackup> {
    if !backup_file_trusted() {
        return None;
    }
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
    if let Some(why) = cur.blocker {
        return Err(why.into());
    }
    secure_dir()?;
    let backup = DnsBackup { interface_index: cur.index, interface_name: cur.name.clone(), interface_guid: cur.guid.clone(), servers: cur.typed.clone(), taken: crate::now_local() };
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
    verify_dir_owner()?;
    let b = saved_backup().ok_or("There is no saved DNS setting to put back.")?;
    // Windows may have renumbered its adapters since the backup: only write to the adapter it was taken from.
    let now = adapter_at(b.interface_index)?;
    if !dns::same_adapter(&b, &now.0, &now.1) {
        return Err("The network adapter this setting was saved from is not at the same place any more, so nothing was changed. Set the DNS servers back by hand in Windows network settings.".into());
    }
    set_servers(b.interface_index, &b.servers)?;
    let _ = std::fs::remove_file(backup_path());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_system_and_administrators_may_own_the_backup_folder() {
        assert!(trusted_owner("S-1-5-18"));
        assert!(trusted_owner("S-1-5-32-544\r\n"));
        // an ordinary user, the Users group, Everyone, and look-alikes
        for sid in ["S-1-5-21-1-2-3-1001", "S-1-5-32-545", "S-1-1-0", "S-1-5-32-5440", "", "S-1-5-18x"] {
            assert!(!trusted_owner(sid), "{sid} must not be trusted");
        }
    }

    #[test]
    fn the_restore_checks_the_folder_owner_before_reading_the_file() {
        let src = include_str!("dns.rs");
        let body = &src[src.find("pub fn restore()").unwrap()..];
        let check = body.find("verify_dir_owner()").unwrap();
        assert!(check < body.find("saved_backup()").unwrap(), "owner check must come first");
        let secure = &src[src.find("fn secure_dir()").unwrap()..src.find("/// The adapter that carries").unwrap()];
        assert!(secure.contains("/setowner") && secure.contains("verify_dir_owner()"));
    }

    #[test]
    fn a_planted_backup_file_is_never_trusted_or_used() {
        let src = include_str!("dns.rs");
        let saved = &src[src.find("pub fn saved_backup()").unwrap()..];
        assert!(saved[..saved.find("fn set_servers").unwrap()].contains("backup_file_trusted()"), "reading the backup checks the file owner");
        let secure = &src[src.find("fn secure_dir()").unwrap()..src.find("/// The adapter that carries").unwrap()];
        assert!(secure.contains("remove_file(backup_path())") && secure.contains("is_reparse_point"));
    }
}

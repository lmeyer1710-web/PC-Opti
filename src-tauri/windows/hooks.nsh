; Runs inside the Tauri NSIS installer/uninstaller (installerHooks).
;
; Automatic fan control is a scheduled task that runs as SYSTEM at every startup. Uninstalling the app has to
; remove it, or the fans would keep being driven by a script nobody can turn off from the app any more.
; Removing a SYSTEM task needs administrator rights and this app installs per user, so the cleanup is run
; elevated (Windows shows its permission prompt). The PawnIO driver is deliberately left in place: other
; programs use it too, and it can be removed from Settings > Apps.

!macro NSIS_HOOK_PREUNINSTALL
  nsExec::ExecToLog 'schtasks.exe /query /tn "PCOpti Fan Control"'
  Pop $0
  ${If} $0 == 0
    ; Ask the task to hand the fans back to the BIOS, wait a moment, then delete it and its folders.
    ExecShellWait "runas" "powershell.exe" '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$$d = Join-Path $$env:ProgramFiles \"PC-Opti\fan-service\"; if (Test-Path -LiteralPath $$d) { Set-Content -LiteralPath (Join-Path $$d \"fan-service-stop\") -Value stop; Start-Sleep -Seconds 6 }; schtasks.exe /end /tn \"PCOpti Fan Control\"; schtasks.exe /delete /tn \"PCOpti Fan Control\" /f; Remove-Item -LiteralPath $$d -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath (Join-Path $$env:ProgramFiles \"PC-Opti\") -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath (Join-Path $$env:ProgramData \"PC-Opti\") -Recurse -Force -ErrorAction SilentlyContinue"' SW_HIDE
    nsExec::ExecToLog 'schtasks.exe /query /tn "PCOpti Fan Control"'
    Pop $0
    ${If} $0 == 0
      ${IfNot} ${Silent}
        MessageBox MB_OK|MB_ICONEXCLAMATION "Automatic fan control is still installed, because permission was not given to remove it.$\r$\n$\r$\nTo remove it, open PowerShell as administrator and run:$\r$\nschtasks /delete /tn $\"PCOpti Fan Control$\" /f"
      ${EndIf}
    ${EndIf}
  ${EndIf}
!macroend

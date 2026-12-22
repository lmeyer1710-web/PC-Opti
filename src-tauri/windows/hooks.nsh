; Runs inside the Tauri NSIS installer/uninstaller (installerHooks).
;
; Automatic fan control is a scheduled task that runs as SYSTEM at every startup. Uninstalling the app has to
; remove it, or the fans would keep being driven by a script nobody can turn off from the app any more.
; Removing a SYSTEM task needs administrator rights and this app installs per user, so the cleanup is run
; elevated (Windows shows its permission prompt). The PawnIO driver is deliberately left in place: other
; programs use it too, and it can be removed from Settings > Apps.
;
; Only these are removed: the task, %ProgramFiles%\PC-Opti\fan-service, %ProgramFiles%\PC-Opti\fan-run and %ProgramData%\PC-Opti\fans (and the
; two parent folders if they end up empty). The journal, scan settings and other app data live in
; %APPDATA%\PC-Opti and are never touched here. Nothing is removed during an update (/UPDATE), which runs this
; uninstaller silently before installing the new version: the fan task must survive it and no prompt may appear.

!macro NSIS_HOOK_PREUNINSTALL
  ${If} $UpdateMode <> 1
  nsExec::ExecToLog 'schtasks.exe /query /tn "PCOpti Fan Control"'
  Pop $0
  ${If} $0 == 0
    ; Ask the task to hand the fans back to the BIOS, wait a moment, then delete it and its folders.
    ExecShellWait "runas" "powershell.exe" '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "$$d = Join-Path $$env:ProgramFiles \"PC-Opti\fan-service\"; if (Test-Path -LiteralPath $$d) { Set-Content -LiteralPath (Join-Path $$d \"fan-service-stop\") -Value stop; Start-Sleep -Seconds 6 }; schtasks.exe /end /tn \"PCOpti Fan Control\"; schtasks.exe /delete /tn \"PCOpti Fan Control\" /f; Remove-Item -LiteralPath $$d -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath (Join-Path $$env:ProgramFiles \"PC-Opti\fan-run\") -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath (Join-Path $$env:ProgramData \"PC-Opti\fans\") -Recurse -Force -ErrorAction SilentlyContinue; foreach ($$p in (Join-Path $$env:ProgramFiles \"PC-Opti\"), (Join-Path $$env:ProgramData \"PC-Opti\")) { if ((Test-Path -LiteralPath $$p) -and -not (Get-ChildItem -LiteralPath $$p -Force)) { Remove-Item -LiteralPath $$p -Force } }"' SW_HIDE
    nsExec::ExecToLog 'schtasks.exe /query /tn "PCOpti Fan Control"'
    Pop $0
    ${If} $0 == 0
      ${IfNot} ${Silent}
        MessageBox MB_OK|MB_ICONEXCLAMATION "Automatic fan control is still installed, because permission was not given to remove it.$\r$\n$\r$\nTo remove it, open PowerShell as administrator and run:$\r$\nschtasks /delete /tn $\"PCOpti Fan Control$\" /f"
      ${EndIf}
    ${EndIf}
  ${EndIf}
  ${EndIf}
!macroend

; --- Rename PC-Opti to Lathe ---
; The product used to be called PC-Opti and installed to %LOCALAPPDATA%\PC-Opti. A new Lathe install goes to
; %LOCALAPPDATA%\Lathe, so before installing, remove an older per-user PC-Opti install; otherwise the PC would end up
; with two copies. The install is found by its display name rather than by a registry key name, because the key name
; is Tauri's choice. The user's settings and data live under %APPDATA% and are not touched by the silent uninstall.
!macro NSIS_HOOK_PREINSTALL
  StrCpy $R2 0
  pcopti_find_old:
    EnumRegKey $R3 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall" $R2
    StrCmp $R3 "" pcopti_find_done
    ReadRegStr $R4 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$R3" "DisplayName"
    StrCmp $R4 "PC-Opti" 0 pcopti_next
      ReadRegStr $R0 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$R3" "UninstallString"
      ReadRegStr $R1 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$R3" "InstallLocation"
      ${If} $R0 != ""
      ${AndIf} $R1 != ""
        DetailPrint "Removing the previous PC-Opti install in $R1"
        ; _?= makes the uninstaller run in place and wait, instead of copying itself to a temp folder and returning at once.
        ExecWait '$R0 /S _?=$R1'
        Delete "$R1\uninstall.exe"
        RMDir "$R1"
      ${EndIf}
      Goto pcopti_find_done
    pcopti_next:
    IntOp $R2 $R2 + 1
    Goto pcopti_find_old
  pcopti_find_done:
!macroend

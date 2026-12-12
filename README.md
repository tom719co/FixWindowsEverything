# FixWindowsEverything

**Copyright © 2026 Tom Watt. All rights reserved.**

One standalone Windows PowerShell script for a maintenance pass on a personal Windows 10 or 11 PC. Uses built-in Windows components. No module downloads, scheduled tasks or automatic restarts.

**Preview build.** PowerShell parsing and simulated update selection have been tested. Live Windows repairs and update installation still need validation on a disposable Windows machine. No tool can detect every infection or fix failing hardware.

## Run

**Download the [ZIP](https://github.com/tom719co/FixWindowsEverything/archive/refs/heads/main.zip), extract all files and double-click Start.cmd.** Approve the Windows administrator prompt. Choose **A** for an audit, **R** for full repairs or **Q** to quit. Back up important data first.

### If PowerShell says running scripts is disabled

Use Start.cmd instead of opening the PS1 directly. From PowerShell in the extracted folder, enter `.\Start.cmd`. Keep both files together. Review both files before running.

The launcher uses 64-bit Windows PowerShell with RemoteSigned for that process only. It checks the script's SHA-256 against the bundled version (LF or CRLF), then removes the Internet download mark from that script only, including in audit mode. It leaves permanent execution policy settings alone. Enforced Group Policy takes precedence. If blocked, check `Get-ExecutionPolicy -List` and consult your administrator. The checksum catches mismatched versions but cannot authenticate the launcher itself.

### Direct commands for 64-bit Windows PowerShell 5.1 as Administrator

For an audit, run the following. It writes local reports, checks component health and queries the update service. It does not request repairs, cleanup, malware scans or update installations.

```powershell
.\FixWindowsEverything.ps1
```

For the full pass, back up important data first, close applications, plug in the PC and allow several hours. Run this single command.

```powershell
.\FixWindowsEverything.ps1 -Repair
```

If a restart is requested, save work, restart manually and run again for deferred work. Use a maintenance window. Driver installations may interrupt networking, audio or video. Check your backup and recovery options before proceeding. If storage is failing, prioritize data recovery over repair.

## What runs

| Area | Audit | Additional work with -Repair |
| --- | --- | --- |
| Health | OS, boot time, pending restart, physical disks, fixed volumes, device status, firewall profiles and common recent System errors | Attempts a restore point. Continues if unavailable. |
| Malware | Defender mode, signature date, real-time status and active detections when available | Refreshes signatures, requests a full scan, asks Defender to remediate active threats and rechecks. Review Windows Security protection history. |
| Cleanup | None | Clears DNS and Delivery Optimization caches. Deletes top-level .tmp files created and last modified over seven days ago in Windows Temp and the running user's local Temp. Skips reparse points. |
| Integrity | DISM CheckHealth | Online NTFS system drive scan, DISM RestoreHealth and SFC scannow. No forced dismount. |
| Updates | Lists visible installation offers and selection decisions | Requests persistent Microsoft Update registration for other Microsoft products and installs eligible software and drivers individually. |

The update pass uses Windows Update Agent. It leaves optional, unassigned, interactive and unaccepted-license offers for review. It screens for upgrades, previews and firmware by category, English title or driver class. Metadata varies by vendor and language, so these filters cannot guarantee exclusion. Review an audit first. Registration can expose additional offers. Domain membership, a Windows Update policy key or a managed update service causes inventory-only update behavior. This heuristic cannot identify every managed device. Use on personal machines only.

## Switches

Combine these with the same command as needed.

- `-SkipDrivers` excludes driver installations.
- `-QuickScan` selects a shorter Defender scan.
- `-SkipCleanup` preserves caches and temporary files.
- `-SkipUpdates` skips update registration, search and installation. Defender signature checks and DISM may still use the network.

## Results and recovery

Open `%LOCALAPPDATA%\FixWindowsEverything` under the account that ran the script. Each run gets a timestamped folder with Run.log, Results.csv and output from native utilities that ran. Review the utility output even when the command exits successfully. Reports can contain device details or local paths. Redact them before sharing.

| Exit | Meaning |
| --- | --- |
| 0 | Completed without tracked warnings or errors. Review informational findings. |
| 1 | Warning or deferred work, or startup failure. Check console output. |
| 2 | At least one step failed. Check the report for restart requests too. |
| 3010 | Restart requested. Rerun afterward. |

For driver regressions, check Device Manager > device Properties > Driver > Roll Back Driver. For problematic patches, review Windows Update > Update history > Uninstall updates. System Restore may help if a restore point exists. Deleted temporary files have no built-in undo. To opt out of other Microsoft product updates, check Windows Update > Advanced options.

## Testing

Run `.\Test-Selection.ps1` to parse the source and exercise 16 simulated offers without running maintenance. For live testing, use a Windows VM snapshot, compare audit and repair reports, check Protection History and Windows Update history, restart if needed, and repeat the audit.

[Microsoft Update registration](https://learn.microsoft.com/windows/win32/wua_sdk/opt-in-to-microsoft-update) · [Update Agent](https://learn.microsoft.com/windows/win32/wua_sdk/searching--downloading--and-installing-updates) · [Defender commands](https://learn.microsoft.com/powershell/module/defender/)

#requires -Version 5.1
# Copyright (c) 2026 Tom Watt. All rights reserved.
<#
.SYNOPSIS
Audit Windows or run a local maintenance pass with -Repair.
.DESCRIPTION
Run in elevated 64-bit Windows PowerShell 5.1. Audit writes reports and
queries update services. Repair also scans, remediates and installs updates.
Review README.md for scope, exclusions and exit codes.
.EXAMPLE
.\FixWindowsEverything.ps1 -Repair
#>
[CmdletBinding()]
param(
    [switch]$Repair,
    [switch]$SkipDrivers,
    [switch]$SkipUpdates,
    [switch]$QuickScan,
    [switch]$SkipCleanup
)
$ErrorActionPreference = 'Stop'

function Write-Result($area,$status,$detail) {
    $item = [pscustomobject]@{
        Time = (Get-Date).ToString('o')
        Area = $area
        Status = $status
        Detail = [string]$detail
    }
    $script:results.Add($item)
    $line = "[$status] $area - $detail"
    Write-Host $line
    Add-Content -LiteralPath $script:log -Value $line -Encoding UTF8
}

function Invoke-Check($area,[scriptblock]$action) {
    Write-Host "Running $area ..."
    try { & $action }
    catch { Write-Result $area ERROR $_.Exception.Message }
}

function Test-Restart {
    return ((Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
        (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
        (New-Object -ComObject Microsoft.Update.SystemInfo).RebootRequired)
}

function Invoke-SystemTool($name,[string[]]$arguments) {
    $exe = Join-Path ([Environment]::SystemDirectory) $name
    $output = Join-Path $script:folder "$name.txt"
    & $exe @arguments | Out-File -LiteralPath $output -Append -Encoding UTF8
    $code = $LASTEXITCODE
    if ($code -eq 3010) {
        $script:restart = $true
        Write-Result $name REBOOT 'Restart requested. Run again after restart.'
    } elseif ($code -ne 0) {
        throw "Exit $code. Review $output and Windows servicing logs."
    } else {
        Write-Result $name INFO "Exit 0. Review findings in $output"
    }
}

function Get-UpdateDecision($update) {
    if ($update.IsHidden -or $update.IsInstalled -or $update.BrowseOnly -or !$update.IsAssigned) { return 'Optional or unassigned' }
    if ($update.Title -match 'preview|firmware|\bBIOS\b|\bUEFI\b|feature update|upgrade to Windows') { return 'Review separately' }
    foreach ($category in $update.Categories) {
        if ($category.CategoryID -eq '3689bdc8-b205-4af4-8d4a-a63924c5e9d5') { return 'OS upgrade' }
    }
    if ($update.Type -eq 2) {
        if ($SkipDrivers) { return 'Drivers excluded' }
        if (!$update.DriverClass -or $update.DriverClass -match 'Firmware|BIOS|UEFI') { return 'Check driver class' }
    } elseif ($update.Type -ne 1) { return 'Unrecognized type' }
    if ($update.InstallationBehavior.CanRequestUserInput) { return 'Interactive' }
    if (!$update.EulaAccepted) { return 'License review required' }
    return 'Eligible'
}

function Install-Offer($session,$offer) {
    $batch = New-Object -ComObject Microsoft.Update.UpdateColl
    [void]$batch.Add($offer)
    if (!$offer.IsDownloaded) {
        $download = $session.CreateUpdateDownloader()
        $download.Updates = $batch
        $dr = $download.Download().GetUpdateResult(0)
        if ($dr.ResultCode -ne 2 -or !$offer.IsDownloaded) {
            throw ('Download result {0}, HRESULT 0x{1:X8}' -f $dr.ResultCode,$dr.HResult)
        }
    }
    $installer = $session.CreateUpdateInstaller()
    $installer.Updates = $batch
    if ($installer.IsBusy) { throw 'Another installation is running.' }
    if ($installer.RebootRequiredBeforeInstallation) {
        $script:restart = $true
        Write-Result $offer.Title REBOOT 'Restart before installation.'
        return
    }
    $installer.AllowSourcePrompts = $false
    $ir = $installer.Install().GetUpdateResult(0)
    if ($ir.RebootRequired) { $script:restart = $true }
    if ($ir.ResultCode -ne 2) {
        throw ('Install result {0}, HRESULT 0x{1:X8}' -f $ir.ResultCode,$ir.HResult)
    }
    Write-Result Updates INSTALLED $offer.Title
}

function Invoke-Updates {
    $mu = '7971f918-a847-4430-9279-4a52d1efe18d'
    $manager = New-Object -ComObject Microsoft.Update.ServiceManager
    $manager.ClientApplicationID = 'FixWindowsEverything'
    $policy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $managed = (Test-Path $policy) -or (Get-CimInstance Win32_ComputerSystem).PartOfDomain -or
        @($manager.Services | Where-Object { $_.IsManaged }).Count -gt 0
    $registered = @($manager.Services | Where-Object { $_.ServiceID -eq $mu -and $_.IsRegisteredWithAU }).Count -gt 0
    if ($managed) {
        Write-Result Updates WARN 'Policy, domain or managed service detected. Inventory only, using default source.'
    } elseif ($Repair -and !$registered) {
        Invoke-Check 'Microsoft Update registration' {
            [void]$manager.AddService2($mu,7,'')
        }
        $manager = New-Object -ComObject Microsoft.Update.ServiceManager
        $registered = @($manager.Services | Where-Object { $_.ServiceID -eq $mu -and $_.IsRegisteredWithAU }).Count -gt 0
        if (!$registered) { Write-Result Updates WARN 'Registration pending or failed. Using default source.' }
    }
    Write-Result Updates INFO "Microsoft Update registered with Automatic Updates = $registered"
    $session = New-Object -ComObject Microsoft.Update.Session
    $session.ClientApplicationID = 'FixWindowsEverything'
    $searcher = $session.CreateUpdateSearcher()
    if ($registered -and !$managed) {
        $searcher.ServerSelection = 3
        $searcher.ServiceID = $mu
    }
    $query = $searcher.Search("IsInstalled=0 and IsHidden=0 and DeploymentAction='Installation'")
    if ($query.ResultCode -ne 2) { throw "Incomplete search, result $($query.ResultCode)" }
    Write-Result Updates INFO "$($query.Updates.Count) offers"
    foreach ($offer in $query.Updates) {
        Invoke-Check $offer.Title {
            $decision = Get-UpdateDecision $offer
            Write-Result Updates INFO "$decision - $($offer.Title)"
            if (!$Repair -or $managed -or $decision -ne 'Eligible') { return }
            if ($script:restart -or (Test-Restart)) {
                $script:restart = $true
                Write-Result Updates DEFERRED $offer.Title
                return
            }
            Install-Offer $session $offer
        }
    }
}

function Invoke-Defender {
    $state = Get-MpComputerStatus
    Write-Result Defender INFO "Mode $($state.AMRunningMode), signatures $($state.AntivirusSignatureLastUpdated)"
    if (!$state.RealTimeProtectionEnabled) { Write-Result Defender WARN 'Real-time protection is off or managed elsewhere.' }
    if (!$state.AntivirusEnabled -or $state.AMRunningMode -ne 'Normal') {
        Write-Result Defender WARN 'Defender is not active in normal mode. Check your antivirus provider.'
        return
    }
    if ($Repair) {
        Invoke-Check Signatures { Update-MpSignature; Write-Result Defender INFO 'Signature update command completed.' }
        $scan = if ($QuickScan) { 'QuickScan' } else { 'FullScan' }
        Invoke-Check $scan {
            Start-MpScan -ScanType $scan
            Write-Result Defender INFO "$scan command returned. Check Protection History."
        }
    }
    $active = @(Get-MpThreat | Where-Object { $_.IsActive })
    if ($Repair -and $active.Count) {
        Write-Result Defender WARN "Requesting remediation for $($active.Count) active threats."
        Remove-MpThreat
        $active = @(Get-MpThreat | Where-Object { $_.IsActive })
    }
    if ($active.Count) { Write-Result Defender WARN "Active threats remaining: $($active.Count). Check Windows Security immediately." }
    else { Write-Result Defender INFO 'No currently active threats reported by Defender.' }
}

function Clear-StaleTemp([string]$root) {
    $dir = Get-Item -LiteralPath $root -Force
    if (!$dir.PSIsContainer -or $dir.Name -ne 'Temp' -or $dir.FullName -notmatch '^[A-Za-z]:\\') { throw 'Unexpected temp path' }
    for ($parent = $dir; $null -ne $parent; $parent = $parent.Parent) {
        if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Redirected path skipped' }
    }
    $limit = [DateTime]::UtcNow.AddDays(-7)
    $count = 0
    $blocked = 0
    foreach ($file in (Get-ChildItem -LiteralPath $dir.FullName -File -Force -Filter '*.tmp')) {
        if ($file.Extension -ne '.tmp' -or $file.LastWriteTimeUtc -ge $limit -or
            $file.CreationTimeUtc -ge $limit -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        try { [IO.File]::Delete($file.FullName); $count++ } catch { $blocked++ }
    }
    Write-Result Temp INFO "$count stale .tmp files removed, $blocked inaccessible."
}

if ($PSVersionTable.PSEdition -ne 'Desktop' -or ![Environment]::Is64BitProcess) {
    throw 'Use 64-bit Windows PowerShell 5.1 as administrator.'
}
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (!$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run as administrator.' }
$os = Get-CimInstance Win32_OperatingSystem
if ($os.ProductType -ne 1 -or [version]$os.Version -lt [version]'10.0') { throw 'Windows 10 or 11 client required.' }
$folder = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('FixWindowsEverything\' + (Get-Date -Format yyyyMMdd-HHmmss-fff))
[void](New-Item -ItemType Directory -Path $folder)
$log = Join-Path $folder 'Run.log'
$results = [Collections.Generic.List[object]]::new()
$restart = $false
$mode = if ($Repair) { 'Repair' } else { 'Audit' }
Write-Host "FixWindowsEverything - Copyright $([char]169) 2026 Tom Watt. All rights reserved."
Write-Result System INFO "$mode | $($os.Caption) $($os.Version) | Boot $($os.LastBootUpTime)"
Write-Host "Reports: $folder"
Invoke-Check Restart {
    $script:restart = Test-Restart
    if ($script:restart) { Write-Result Restart REBOOT 'Restart pending at launch.' }
}
Invoke-Check Storage {
    foreach ($disk in (Get-PhysicalDisk)) {
        $level = if ($disk.HealthStatus -eq 'Healthy') { 'INFO' } else { 'WARN' }
        Write-Result Storage $level "$($disk.FriendlyName) $($disk.HealthStatus)"
    }
}
Invoke-Check Volumes {
    foreach ($v in (Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter })) {
        $level = if ($v.HealthStatus -ne 'Healthy' -or $v.SizeRemaining -lt 10GB) { 'WARN' } else { 'INFO' }
        Write-Result Volume $level ("{0}: {1}, {2:N1} GB free" -f $v.DriveLetter,$v.HealthStatus,($v.SizeRemaining / 1GB))
    }
}
Invoke-Check Devices {
    $bad = @(Get-PnpDevice -PresentOnly | Where-Object { $_.Status -ne 'OK' })
    Write-Result Devices INFO "$($bad.Count) present devices with non-OK status"
    foreach ($device in $bad) { Write-Result Devices WARN "$($device.FriendlyName) $($device.Status)" }
}
Invoke-Check Firewall {
    foreach ($fwProfile in (Get-NetFirewallProfile -PolicyStore ActiveStore)) {
        $level = if ($fwProfile.Enabled -eq 'True') { 'INFO' } else { 'WARN' }
        Write-Result Firewall $level "$($fwProfile.Name) enabled = $($fwProfile.Enabled)"
    }
}
Invoke-Check 'System events' {
    $events = @(Get-WinEvent -FilterHashtable @{LogName='System';StartTime=(Get-Date).AddDays(-7)} -MaxEvents 2000 |
        Where-Object { $_.Level -in 1,2 } | Group-Object ProviderName,Id | Sort-Object Count -Descending | Select-Object -First 10)
    foreach ($group in $events) { Write-Result Events INFO "$($group.Name) x $($group.Count)" }
}
if ($Repair) {
    Invoke-Check Restore {
        $before = @(Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1)
        Checkpoint-Computer -Description 'FixWindowsEverything before maintenance' -RestorePointType MODIFY_SETTINGS -WarningAction Stop
        $after = @(Get-ComputerRestorePoint | Sort-Object SequenceNumber -Descending | Select-Object -First 1)
        if (!$after.Count -or ($before.Count -and $before[0].SequenceNumber -eq $after[0].SequenceNumber)) { throw 'No new restore point confirmed.' }
        Write-Result Restore INFO "Created point $($after[0].SequenceNumber)"
    }
}
Invoke-Check Defender { Invoke-Defender }
if ($Repair -and !$SkipCleanup) {
    Invoke-Check 'DNS cache' { Clear-DnsClientCache; Write-Result DNS INFO 'Resolver cache cleared.' }
    Invoke-Check 'Delivery Optimization' {
        Delete-DeliveryOptimizationCache -Force
        Write-Result Cache INFO 'Delivery Optimization cleanup requested.'
    }
    Invoke-Check 'Windows temp' { Clear-StaleTemp (Join-Path $os.WindowsDirectory Temp) }
    Invoke-Check 'User temp' { Clear-StaleTemp (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) Temp) }
}
if ($Repair -and !$restart) {
    Invoke-Check 'Disk scan' {
        if ((Get-Volume -DriveLetter $os.SystemDrive[0]).FileSystem -eq 'NTFS') {
            Invoke-SystemTool chkdsk.exe @($os.SystemDrive,'/scan')
        } else { Write-Result Disk WARN 'Online NTFS scan unavailable.' }
    }
    Invoke-Check DISM { Invoke-SystemTool dism.exe @('/Online','/Cleanup-Image','/RestoreHealth') }
    if (!$restart) { Invoke-Check SFC { Invoke-SystemTool sfc.exe @('/scannow') } }
} elseif ($Repair) {
    Write-Result Servicing DEFERRED 'Restart and rerun for CHKDSK, DISM and SFC.'
} else {
    Invoke-Check DISM { Invoke-SystemTool dism.exe @('/Online','/Cleanup-Image','/CheckHealth') }
}
if (!$SkipUpdates) { Invoke-Check Updates { Invoke-Updates } }
Invoke-Check Restart {
    if ($script:restart -or (Test-Restart)) {
        $script:restart = $true
        Write-Result Restart REBOOT 'Save work, restart manually and run again.'
    }
}
$issues = @($results | Where-Object { $_.Status -in 'WARN','ERROR','DEFERRED','REBOOT' })
$results | Export-Csv -LiteralPath (Join-Path $folder 'Results.csv') -NoTypeInformation -Encoding UTF8
if ($issues.Count) { $issues | Format-Table Area,Status,Detail -Wrap -AutoSize | Out-Host }
Write-Host "$mode finished. Review $folder including native tool output."
if ($results.Status -contains 'ERROR') { exit 2 }
if ($restart) { exit 3010 }
if ($issues.Count) { exit 1 }
exit 0

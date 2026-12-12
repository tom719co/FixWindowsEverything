# Copyright (c) 2026 Tom Watt. All rights reserved.
# Offline regression tests. Only load the decision function from the parsed source.
$ErrorActionPreference = 'Stop'
$path = Join-Path $PSScriptRoot 'FixWindowsEverything.ps1'
$errorsFound = $null
$tree = [System.Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errorsFound)
if ($errorsFound.Count) { throw ($errorsFound | Out-String) }
$fn = $tree.Find({param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Get-UpdateDecision'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
$SkipDrivers = $false
$baseline = @{
 Title='Security update'; Type=1; IsAssigned=$true; EulaAccepted=$true
 IsInstalled=$false; BrowseOnly=$false; IsHidden=$false; Categories=@()
 InstallationBehavior=@{CanRequestUserInput=$false}
}
function Assert-Offer($changes,$expected) {
    $offer = $baseline.Clone()
    foreach ($key in $changes.Keys) { $offer[$key] = $changes[$key] }
    $actual = Get-UpdateDecision $offer
    if (($actual -eq 'Eligible') -ne $expected) { throw "Unexpected decision $actual for $($changes | Out-String)" }
}
Assert-Offer @{} $true
Assert-Offer @{Type=2;DriverClass='Display'} $true
Assert-Offer @{Type=2;DriverClass='Firmware'} $false
Assert-Offer @{Type=2} $false
Assert-Offer @{Type=3} $false
Assert-Offer @{Title='Cumulative update preview'} $false
Assert-Offer @{Title='UEFI update'} $false
Assert-Offer @{BrowseOnly=$true} $false
Assert-Offer @{IsHidden=$true} $false
Assert-Offer @{IsAssigned=$false} $false
Assert-Offer @{IsInstalled=$true} $false
Assert-Offer @{EulaAccepted=$false} $false
Assert-Offer @{Categories=@(@{CategoryID='3689bdc8-b205-4af4-8d4a-a63924c5e9d5'})} $false
Assert-Offer @{InstallationBehavior=@{CanRequestUserInput=$true}} $false
$SkipDrivers = $true
Assert-Offer @{Type=2;DriverClass='Display'} $false
Assert-Offer @{} $true
Write-Host 'Parse and 16 update selection cases passed.'

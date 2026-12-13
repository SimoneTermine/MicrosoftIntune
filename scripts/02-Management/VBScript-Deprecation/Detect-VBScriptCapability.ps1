#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only VBScript capability detection. Not an application compatibility test.
.DESCRIPTION
  Exit 0 Installed; 1 NotPresent; 2 other/unknown/error. Detection only, never attach automatic restore.
#>
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
# Shared read-only functions; embedded so each Intune detection script is standalone.
function Get-VbsCapabilityEvidence {
    try {
        $items = @(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
        $state = if ($items.Count -eq 0) { 'NotFound' }
            elseif ($items.Count -ne 1) { 'Ambiguous' }
            else {
                switch ([string]$items[0].State) {
                    'Installed' { 'Installed' }
                    'NotPresent' { 'NotPresent' }
                    'Removed' { 'Removed' }
                    'Staged' { 'Staged' }
                    'InstallPending' { 'InstallPending' }
                    'UninstallPending' { 'UninstallPending' }
                    default { 'OtherState' }
                }
            }
        [pscustomobject]@{ State = $state; Coverage = 'Queried' }
    } catch { [pscustomobject]@{ State = 'QueryFailed'; Coverage = 'Failed' } }
}

if ($env:OS -ne 'Windows_NT') { Write-Output 'CapabilityState=UnsupportedOS'; exit 2 }
$cap = Get-VbsCapabilityEvidence
Write-Output "CapabilityState=$($cap.State); Coverage=$($cap.Coverage)"
switch ($cap.State) { 'Installed' { exit 0 } 'NotPresent' { exit 1 } default { exit 2 } }

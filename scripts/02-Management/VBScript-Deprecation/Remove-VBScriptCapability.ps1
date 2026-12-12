#Requires -Version 5.1
<#
.SYNOPSIS
  Removes the VBScript FOD on a pilot/lab Windows endpoint, after explicit approval.
.DESCRIPTION
  Dry-run by default; -Execute and interactive ShouldProcess confirmation required.
  Removal is a compatibility test, not an exact simulation of a future OS default.
#>
[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
param([switch]$Execute)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run elevated.' }
$items = @(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
if ($items.Count -ne 1) { throw "Expected exactly one VBScript capability, found $($items.Count). No changes made." }
$cap = $items[0]
if ($cap.State -ne 'Installed') { Write-Output "No removal needed: $($cap.Name) state $($cap.State)."; return }
if (-not $Execute) { Write-Output "DRY RUN: Would remove $($cap.Name). Specify -Execute and approve the prompt for a lab/pilot test."; return }
if ($PSCmdlet.ShouldProcess($cap.Name, 'Remove Windows capability')) {
    $outcome = Remove-WindowsCapability -Online -Name $cap.Name -ErrorAction Stop
    $after = @(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
    Write-Output "After removal: $($after[0].State); RestartNeeded: $($outcome.RestartNeeded)."
}

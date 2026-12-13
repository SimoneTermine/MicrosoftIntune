#Requires -Version 5.1
<#
.SYNOPSIS
  Remove the VBScript FOD on an isolated pilot Windows endpoint only.
.DESCRIPTION
  Dry run by default. Requires -Execute, elevated interactive non-SYSTEM context,
  ShouldProcess approval (unless explicitly suppressed) and a typed confirmation.
  Not intended for unattended deployment. No automatic reboot.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([switch]$Execute)
$ErrorActionPreference='Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$principal=[Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run elevated.' }
$items=@(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
if ($items.Count -ne 1) { throw 'Expected exactly one VBScript capability; no change.' }
$cap=$items[0]
if ($cap.State -ne 'Installed') { if ($cap.State -eq 'NotPresent') { Write-Output 'Already not present.'; return }; throw 'Unexpected capability state; no change.' }
if (-not $Execute) { Write-Output "DRY RUN: Would remove $($cap.Name). No changes made."; return }
if ($identity.IsSystem -or -not [Environment]::UserInteractive) { throw 'Mutation requires an interactive administrator, not SYSTEM.' }
if ($PSCmdlet.ShouldProcess($cap.Name,'Remove Windows capability')) {
    if ((Read-Host 'Isolated pilot only. Type REMOVE to continue') -cne 'REMOVE') { Write-Output 'Cancelled. No changes made.'; return }
    $result = Remove-WindowsCapability -Online -Name $cap.Name -ErrorAction Stop
    $after=@(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
    $state=if ($after.Count -eq 1) { [string]$after[0].State } else { 'Unknown' }
    Write-Output "CapabilityState=$state; RestartNeeded=$($result.RestartNeeded). Verify state again after any required restart."
}

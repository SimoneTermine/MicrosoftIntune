#Requires -Version 5.1
<#
.SYNOPSIS
  Restore the VBScript FOD on an isolated pilot Windows endpoint only.
.DESCRIPTION
  Dry run by default. Requires -Execute, elevated interactive non-SYSTEM context,
  ShouldProcess approval (unless explicitly suppressed) and a typed confirmation.
  Not intended for unattended deployment. No automatic reboot.
#>
[CmdletBinding(SupportsShouldProcess=$true,ConfirmImpact='High')]
param([switch]$Execute,[string]$Source,[switch]$LimitAccess)
$ErrorActionPreference='Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$principal=[Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run elevated.' }
$items=@(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
if ($items.Count -ne 1) { throw 'Expected exactly one VBScript capability; no change.' }
$cap=$items[0]
if ($cap.State -eq 'Installed') { Write-Output 'Already installed.'; return }
if ($cap.State -ne 'NotPresent') { throw 'Unexpected capability state; no change.' }
if ($LimitAccess -and -not $Source) { throw 'Specify a compatible FOD source with LimitAccess.' }
if (-not $Execute) { Write-Output "DRY RUN: Would install $($cap.Name). No changes made."; return }
if ($identity.IsSystem -or -not [Environment]::UserInteractive) { throw 'Mutation requires an interactive administrator, not SYSTEM.' }
if ($PSCmdlet.ShouldProcess($cap.Name,'Install Windows capability')) {
    if ((Read-Host 'Isolated pilot only. Type RESTORE to continue') -cne 'RESTORE') { Write-Output 'Cancelled. No changes made.'; return }
    $options=@{Online=$true;Name=$cap.Name;ErrorAction='Stop'}
    if ($Source) { $options.Source=$Source }
    if ($LimitAccess) { $options.LimitAccess=$true }
    $result=Add-WindowsCapability @options
    $after=@(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
    $state=if ($after.Count -eq 1) { [string]$after[0].State } else { 'Unknown' }
    Write-Output "CapabilityState=$state; RestartNeeded=$($result.RestartNeeded). Verify state again after any required restart."
}

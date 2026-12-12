#Requires -Version 5.1
<#
.SYNOPSIS
  Restores the VBScript FOD temporarily on a Windows pilot device.
.DESCRIPTION
  Dry-run by default; -Execute and interactive ShouldProcess confirmation required.
  Restore is not possible on builds where the capability has been removed permanently.
.EXAMPLE
  .\Restore-VBScriptCapability.ps1 -Execute
#>
[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
param(
    [switch]$Execute,
    [string]$Source
)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Run elevated.' }
$items = @(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
if ($items.Count -ne 1) { throw "Expected exactly one VBScript capability, found $($items.Count). No changes made." }
$cap = $items[0]
if ($cap.State -eq 'Installed') { Write-Output "Already installed: $($cap.Name)."; return }
if ($cap.State -notin @('NotPresent', 'Removed')) { throw "Unsupported capability state: $($cap.State)." }
if (-not $Execute) { Write-Output "DRY RUN: Would install $($cap.Name). Specify -Execute and approve the prompt."; return }
if ($PSCmdlet.ShouldProcess($cap.Name, 'Install Windows capability')) {
    $options = @{ Online = $true; Name = $cap.Name; ErrorAction = 'Stop' }
    if ($Source) { $options.Source = $Source }
    $outcome = Add-WindowsCapability @options
    $after = @(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
    Write-Output "After installation: $($after[0].State); RestartNeeded: $($outcome.RestartNeeded)."
}

#Requires -Version 5.1
<#
.SYNOPSIS
  Read-only capability detection for Intune or local use.
.DESCRIPTION
  Exit 0: installed. Exit 1: found but not installed. Exit 2: unknown/error.
  Do NOT pair with automated installation as an Intune Remediation without explicit change approval.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
try {
    if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
    $items = @(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop)
    if ($items.Count -eq 0) {
        Write-Output 'VBScript capability not found in this Windows image; availability unknown or removed.'
        exit 2
    }
    if (@($items | Where-Object { $_.State -eq 'Installed' }).Count -gt 0) {
        Write-Output 'VBScript capability: Installed. This does not indicate actual usage.'
        exit 0
    }
    $states = ($items | ForEach-Object { "$($_.Name):$($_.State)" }) -join '; '
    Write-Output "VBScript capability: not installed ($states). Verify application compatibility before changing state."
    exit 1
} catch {
    Write-Output "VBScript capability: query failed ($($_.Exception.Message))."
    exit 2
}

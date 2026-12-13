#Requires -Version 5.1
<#
.SYNOPSIS
  Standalone detection-only script for Intune Remediations. No remediation.
.DESCRIPTION
  Exit 1: usage, candidates, or evidence gap needs review. Exit 0: no observation within scope.
  No event messages, paths, command lines or user/device identifiers are emitted or persisted.
  Edit the two defaults before uploading if a different observation window is needed.
#>
[CmdletBinding()]
param([ValidateRange(1,365)][int]$Days=30,[ValidateRange(1,10000)][int]$MaxEvents=1000)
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
function Test-VbsNoEventsError($Record) {
    return ($Record.FullyQualifiedErrorId -like 'NoMatchingEventsFound*')
}
function Get-VbsProviderState {
    param([string]$Provider, [int]$ObservedEvents)
    if ($Provider -eq 'Unverified' -and $ObservedEvents -gt 0) { return 'ObservedInLog' }
    return $Provider
}
function Get-VbsEventEvidence {
    param([int]$Days, [int]$MaxEvents)
    $start = (Get-Date).AddDays(-$Days)
    $history = 'Unknown'; $oldest = $null; $provider = 'Unverified'
    $query = 'OK'; $truncated = $false; $count = 0
    try {
        $log = Get-WinEvent -ListLog Application -ErrorAction Stop
        if (-not $log.IsEnabled) { $history = 'Disabled' }
        else {
            try {
                $first = Get-WinEvent -LogName Application -Oldest -MaxEvents 1 -ErrorAction Stop
                $oldest = $first.TimeCreated
                if ($null -ne $oldest) {
                    if ($oldest -le $start) { $history = 'WindowAvailable' } else { $history = 'ShortHistory' }
                }
            } catch { if (Test-VbsNoEventsError $_) { $history = 'Empty' } }
        }
    } catch { $history = 'Unknown' }
    try {
        $null = Get-WinEvent -ListProvider 'VBScriptDeprecationAlert' -ErrorAction Stop
        $provider = 'Registered'
    } catch { $provider = 'Unverified' }
    try {
        # XPath avoids dependence on provider metadata being registered for the query itself.
        $ms = [long]$Days * 86400000
        $xpath = "*[System[Provider[@Name='VBScriptDeprecationAlert'] and EventID=4096 and TimeCreated[timediff(@SystemTime) <= $ms]]]"
        $records = @(Get-WinEvent -LogName Application -FilterXPath $xpath -MaxEvents ($MaxEvents + 1) -ErrorAction Stop)
        $truncated = $records.Count -gt $MaxEvents
        $count = [Math]::Min($MaxEvents, $records.Count)
        $provider = Get-VbsProviderState -Provider $provider -ObservedEvents $count

    } catch { if (-not (Test-VbsNoEventsError $_)) { $query = 'Failed'; $count = $null } }
    [pscustomobject]@{
        Query = $query; Provider = $provider; History = $history; Truncated = $truncated
        RequestedDays = $Days; OldestApplicationEvent = $oldest; ObservedEvents = $count
        MaxEvents = $MaxEvents
    }
}
function Get-VbsTaskEvidence {
    $count = 0; $coverage = 'OK'
    try {
        foreach ($task in (Get-ScheduledTask -ErrorAction Stop)) {
            foreach ($action in @($task.Actions)) {
                $command = "$($action.Execute) $($action.Arguments)"
                if ($command -match '(?i)(?:\b(?:wscript|cscript|mshta)(?:\.exe)?\b|\.(?:vbs|vbe|wsf|hta)\b)') {
                    $count++

                }
            }
        }
    } catch { $coverage = 'FailedOrPartial' }
    [pscustomobject]@{ CandidateActions=$count; Coverage=$coverage }
}
function Get-VbsUsageStatus {
    param($Events, $Tasks, [int]$FileCandidates=0)
    if ($null -ne $Events.ObservedEvents -and $Events.ObservedEvents -gt 0) { return 'Detected' }
    if ($Tasks.CandidateActions -gt 0 -or $FileCandidates -gt 0) { return 'PotentialDependency' }
    if ($Events.Query -ne 'OK' -or $Events.Provider -notin @('Registered','ObservedInLog') -or $Events.History -ne 'WindowAvailable' -or $Events.Truncated -or $Tasks.Coverage -ne 'OK') { return 'Unknown' }
    return 'NotObserved'
}
function Get-VbsCoverage {
    param($Events, $Tasks, $Capability)
    if ($Events.Query -ne 'OK' -or $Events.Provider -notin @('Registered','ObservedInLog') -or $Events.History -ne 'WindowAvailable' -or $Events.Truncated -or $Tasks.Coverage -ne 'OK' -or $Capability.State -notin @('Installed','NotPresent')) { return 'Limited' }
    return 'AvailableWithinScope'
}

if ($env:OS -ne 'Windows_NT') { Write-Output 'UsageStatus=Unknown; Coverage=Limited; Reason=UnsupportedOS'; exit 1 }
try {
    $cap = Get-VbsCapabilityEvidence
    $evt = Get-VbsEventEvidence -Days $Days -MaxEvents $MaxEvents
    $task = Get-VbsTaskEvidence
    $status = Get-VbsUsageStatus -Events $evt -Tasks $task
    if ($status -eq 'NotObserved' -and $cap.State -notin @('Installed','NotPresent')) { $status = 'Unknown' }
    $coverage = Get-VbsCoverage -Events $evt -Tasks $task -Capability $cap
    $observed = if ($null -eq $evt.ObservedEvents) { 'Unknown' } else { [string]$evt.ObservedEvents }
    Write-Output "UsageStatus=$status; CapabilityState=$($cap.State); ObservedEvents=$observed; EventTruncated=$($evt.Truncated); TaskCandidateActions=$($task.CandidateActions); Coverage=$coverage; EventQuery=$($evt.Query); Provider=$($evt.Provider); History=$($evt.History); TaskQuery=$($task.Coverage); Days=$Days"
    if ($status -eq 'NotObserved' -and $coverage -eq 'AvailableWithinScope') { exit 0 }
    exit 1
} catch { Write-Output 'UsageStatus=Unknown; Coverage=Limited; Reason=UnexpectedError'; exit 1 }

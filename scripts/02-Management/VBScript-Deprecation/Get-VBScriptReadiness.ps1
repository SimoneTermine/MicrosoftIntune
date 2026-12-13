#Requires -Version 5.1
<#
.SYNOPSIS
  Local Windows client VBScript assessment. No system configuration changes.
.DESCRIPTION
  By default exports counts and collection indicators, not paths, hostnames or event messages.
  IncludeSensitiveDetails is for authorized local analysis only. Never deploy that option through Intune.
  ObservedEvents is bounded by MaxEvents; no observed events is not a compatibility verdict.
#>
[CmdletBinding()]
param(
    [string[]]$ScanPath = @(),
    [ValidateRange(1,365)][int]$Days = 30,
    [ValidateRange(1,10000)][int]$MaxEvents = 1000,
    [ValidateRange(1,50000)][int]$MaxFileMatches = 2000,
    [string]$OutFile,
    [switch]$IncludeSensitiveDetails
)
$ErrorActionPreference = 'Stop'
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
function Get-VbsEventPayload {
    param([xml]$Xml)
    $known = @('ProcessName','ProcessTree','ProcessTreeEnhanced','CallStack')
    $fields = @{}
    $warning = $null
    $nodes = $Xml.SelectNodes("/*[local-name()='Event']/*[local-name()='EventData']/*[local-name()='Data']")
    foreach ($node in $nodes) {
        $key = $node.GetAttribute('Name')
        if ($key -in $known) { $fields[$key] = $node.InnerText }
    }
    foreach ($node in $nodes) {
        if ($node.GetAttribute('Name')) { continue }
        $value = $node.InnerText
        if ($value -match '(?s)^\s*(ProcessName|ProcessTree|ProcessTreeEnhanced|CallStack)\s*=\s*(.*?)\s*
    param([int]$Days, [int]$MaxEvents, [switch]$IncludeSensitiveDetails)
    $start = (Get-Date).AddDays(-$Days)
    $history = 'Unknown'; $oldest = $null; $provider = 'Unverified'
    $query = 'OK'; $truncated = $false; $count = 0
    $detail = [System.Collections.Generic.List[object]]::new()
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
        if ($IncludeSensitiveDetails) {
            foreach ($record in ($records | Select-Object -First $MaxEvents)) {
                $fields = @{}
                $warning = $null
                try {
                    $payload = Get-VbsEventPayload -Xml ([xml]$record.ToXml())
                    $fields = $payload.Fields
                    $warning = $payload.WarningText
                } catch { }
                # Local opt-in only: formatted Message may be empty.
                $message = $null
                if ($fields.Count -lt 4) {
                    try { $message = $record.Message } catch {}
                    if ([string]::IsNullOrWhiteSpace($message)) { $message = $warning }
                }
                $detail.Add([pscustomobject]@{
                    TimeCreated = $record.TimeCreated; RecordId = $record.RecordId
                    ProcessName = $fields['ProcessName']; ProcessTree = $fields['ProcessTree']
                    ProcessTreeEnhanced = $fields['ProcessTreeEnhanced']
                    CallStack = $fields['CallStack']; MessageFallback = $message
                })
            }
        }
    } catch { if (-not (Test-VbsNoEventsError $_)) { $query = 'Failed'; $count = $null } }
    [pscustomobject]@{
        Query = $query; Provider = $provider; History = $history; Truncated = $truncated
        RequestedDays = $Days; OldestApplicationEvent = $oldest; ObservedEvents = $count
        MaxEvents = $MaxEvents; Details = $detail.ToArray()
    }
}
function Get-VbsTaskEvidence {
    param([switch]$IncludeSensitiveDetails)
    $count = 0; $coverage = 'OK'; $details = [System.Collections.Generic.List[object]]::new()
    try {
        foreach ($task in (Get-ScheduledTask -ErrorAction Stop)) {
            foreach ($action in @($task.Actions)) {
                $command = "$($action.Execute) $($action.Arguments)"
                if ($command -match '(?i)(?:\b(?:wscript|cscript|mshta)(?:\.exe)?\b|\.(?:vbs|vbe|wsf|hta)\b)') {
                    $count++
                    if ($IncludeSensitiveDetails) {
                        $details.Add([pscustomobject]@{ TaskPath=$task.TaskPath; TaskName=$task.TaskName; Execute=$action.Execute; Arguments=$action.Arguments })
                    }
                }
            }
        }
    } catch { $coverage = 'FailedOrPartial' }
    [pscustomobject]@{ CandidateActions=$count; Coverage=$coverage; Details=$details.ToArray() }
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

function Get-VbsFileEvidence {
    param([string[]]$Paths,[int]$Limit,[switch]$IncludeSensitiveDetails)
    $matchCount = 0; $truncated = $false; $failureCount = 0; $missing = 0
    $details = [System.Collections.Generic.List[object]]::new()
    foreach ($path in $Paths) {
        try {
            if (-not (Test-Path -LiteralPath $path -PathType Container -ErrorAction Stop)) { $missing++; continue }
            $scanErrors = @()
            $remaining = $Limit - $matchCount + 1
            $found = @(Get-ChildItem -LiteralPath $path -File -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable scanErrors |
                Where-Object { $_.Extension -in @('.vbs','.vbe','.wsf','.hta') } | Select-Object -First $remaining)
            $failureCount += @($scanErrors).Count
            foreach ($file in $found) {
                if ($matchCount -ge $Limit) { $truncated = $true; break }
                $matchCount++
                if ($IncludeSensitiveDetails) { $details.Add([pscustomobject]@{ Path=$file.FullName; Extension=$file.Extension; LengthBytes=$file.Length }) }
            }
            if ($truncated) { break }
        } catch { $failureCount++ }
    }
    $coverage = if ($Paths.Count -eq 0) { 'NotRequested' } elseif ($truncated -or $failureCount -gt 0 -or $missing -gt 0) { 'Partial' } else { 'OK' }
    [pscustomobject]@{ CandidateFiles=$matchCount; Coverage=$coverage; Truncated=$truncated; ErrorCount=$failureCount; MissingPathCount=$missing; RequestedPaths=$Paths.Count; Details=$details.ToArray() }
}
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
$cap = Get-VbsCapabilityEvidence
$evt = Get-VbsEventEvidence -Days $Days -MaxEvents $MaxEvents -IncludeSensitiveDetails:$IncludeSensitiveDetails
$task = Get-VbsTaskEvidence -IncludeSensitiveDetails:$IncludeSensitiveDetails
$file = Get-VbsFileEvidence -Paths $ScanPath -Limit $MaxFileMatches -IncludeSensitiveDetails:$IncludeSensitiveDetails
$status = Get-VbsUsageStatus -Events $evt -Tasks $task -FileCandidates $file.CandidateFiles
if ($status -eq 'NotObserved' -and $cap.State -notin @('Installed','NotPresent')) { $status = 'Unknown' }
if ($status -eq 'NotObserved' -and $file.Coverage -eq 'Partial') { $status = 'Unknown' }
$coverage = Get-VbsCoverage -Events $evt -Tasks $task -Capability $cap
if ($file.Coverage -eq 'Partial') { $coverage = 'Limited' }
$result = [ordered]@{
    SchemaVersion='2.0'; CollectedAtUtc=(Get-Date).ToUniversalTime().ToString('o')
    SensitiveDetailsIncluded=[bool]$IncludeSensitiveDetails
    Capability=$cap; UsageStatus=$status; Coverage=$coverage
    EventEvidence=$evt; ScheduledTaskEvidence=$task; FileEvidence=$file
    Notes='Counts are bounded, task actions and file matches are candidates. No observation is not proof of compatibility. Log history is an estimate, not proof of continuous logging.'
}
$json = $result | ConvertTo-Json -Depth 9
if ($OutFile) {
    $full = [System.IO.Path]::GetFullPath($OutFile)
    if (-not (Test-Path -LiteralPath (Split-Path -Parent $full) -PathType Container)) { throw 'Output directory does not exist.' }
    [System.IO.File]::WriteAllText($full,$json,[System.Text.UTF8Encoding]::new($false))
}
$json
) {
            $key = $Matches[1]
            $parsed = $Matches[2]
            if ($parsed.Length -ge 2 -and $parsed.StartsWith('"') -and $parsed.EndsWith('"')) {
                $parsed = $parsed.Substring(1, $parsed.Length - 2)
            }
            if (-not $fields.ContainsKey($key)) { $fields[$key] = $parsed }
        } elseif (-not $warning -and -not [string]::IsNullOrWhiteSpace($value)) {
            $warning = $value
        }
    }
    [pscustomobject]@{ Fields = $fields; WarningText = $warning }
}
function Get-VbsEventEvidence {
    param([int]$Days, [int]$MaxEvents, [switch]$IncludeSensitiveDetails)
    $start = (Get-Date).AddDays(-$Days)
    $history = 'Unknown'; $oldest = $null; $provider = 'Unverified'
    $query = 'OK'; $truncated = $false; $count = 0
    $detail = [System.Collections.Generic.List[object]]::new()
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
        if ($IncludeSensitiveDetails) {
            foreach ($record in ($records | Select-Object -First $MaxEvents)) {
                $fields = @{}
                $warning = $null
                try {
                    $payload = Get-VbsEventPayload -Xml ([xml]$record.ToXml())
                    $fields = $payload.Fields
                    $warning = $payload.WarningText
                } catch { }
                # Local opt-in only: formatted Message may be empty.
                $message = $null
                if ($fields.Count -lt 4) {
                    try { $message = $record.Message } catch {}
                    if ([string]::IsNullOrWhiteSpace($message)) { $message = $warning }
                }
                $detail.Add([pscustomobject]@{
                    TimeCreated = $record.TimeCreated; RecordId = $record.RecordId
                    ProcessName = $fields['ProcessName']; ProcessTree = $fields['ProcessTree']
                    ProcessTreeEnhanced = $fields['ProcessTreeEnhanced']
                    CallStack = $fields['CallStack']; MessageFallback = $message
                })
            }
        }
    } catch { if (-not (Test-VbsNoEventsError $_)) { $query = 'Failed'; $count = $null } }
    [pscustomobject]@{
        Query = $query; Provider = $provider; History = $history; Truncated = $truncated
        RequestedDays = $Days; OldestApplicationEvent = $oldest; ObservedEvents = $count
        MaxEvents = $MaxEvents; Details = $detail.ToArray()
    }
}
function Get-VbsTaskEvidence {
    param([switch]$IncludeSensitiveDetails)
    $count = 0; $coverage = 'OK'; $details = [System.Collections.Generic.List[object]]::new()
    try {
        foreach ($task in (Get-ScheduledTask -ErrorAction Stop)) {
            foreach ($action in @($task.Actions)) {
                $command = "$($action.Execute) $($action.Arguments)"
                if ($command -match '(?i)(?:\b(?:wscript|cscript|mshta)(?:\.exe)?\b|\.(?:vbs|vbe|wsf|hta)\b)') {
                    $count++
                    if ($IncludeSensitiveDetails) {
                        $details.Add([pscustomobject]@{ TaskPath=$task.TaskPath; TaskName=$task.TaskName; Execute=$action.Execute; Arguments=$action.Arguments })
                    }
                }
            }
        }
    } catch { $coverage = 'FailedOrPartial' }
    [pscustomobject]@{ CandidateActions=$count; Coverage=$coverage; Details=$details.ToArray() }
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

function Get-VbsFileEvidence {
    param([string[]]$Paths,[int]$Limit,[switch]$IncludeSensitiveDetails)
    $matchCount = 0; $truncated = $false; $failureCount = 0; $missing = 0
    $details = [System.Collections.Generic.List[object]]::new()
    foreach ($path in $Paths) {
        try {
            if (-not (Test-Path -LiteralPath $path -PathType Container -ErrorAction Stop)) { $missing++; continue }
            $scanErrors = @()
            $remaining = $Limit - $matchCount + 1
            $found = @(Get-ChildItem -LiteralPath $path -File -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable scanErrors |
                Where-Object { $_.Extension -in @('.vbs','.vbe','.wsf','.hta') } | Select-Object -First $remaining)
            $failureCount += @($scanErrors).Count
            foreach ($file in $found) {
                if ($matchCount -ge $Limit) { $truncated = $true; break }
                $matchCount++
                if ($IncludeSensitiveDetails) { $details.Add([pscustomobject]@{ Path=$file.FullName; Extension=$file.Extension; LengthBytes=$file.Length }) }
            }
            if ($truncated) { break }
        } catch { $failureCount++ }
    }
    $coverage = if ($Paths.Count -eq 0) { 'NotRequested' } elseif ($truncated -or $failureCount -gt 0 -or $missing -gt 0) { 'Partial' } else { 'OK' }
    [pscustomobject]@{ CandidateFiles=$matchCount; Coverage=$coverage; Truncated=$truncated; ErrorCount=$failureCount; MissingPathCount=$missing; RequestedPaths=$Paths.Count; Details=$details.ToArray() }
}
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }
$cap = Get-VbsCapabilityEvidence
$evt = Get-VbsEventEvidence -Days $Days -MaxEvents $MaxEvents -IncludeSensitiveDetails:$IncludeSensitiveDetails
$task = Get-VbsTaskEvidence -IncludeSensitiveDetails:$IncludeSensitiveDetails
$file = Get-VbsFileEvidence -Paths $ScanPath -Limit $MaxFileMatches -IncludeSensitiveDetails:$IncludeSensitiveDetails
$status = Get-VbsUsageStatus -Events $evt -Tasks $task -FileCandidates $file.CandidateFiles
if ($status -eq 'NotObserved' -and $cap.State -notin @('Installed','NotPresent')) { $status = 'Unknown' }
if ($status -eq 'NotObserved' -and $file.Coverage -eq 'Partial') { $status = 'Unknown' }
$coverage = Get-VbsCoverage -Events $evt -Tasks $task -Capability $cap
if ($file.Coverage -eq 'Partial') { $coverage = 'Limited' }
$result = [ordered]@{
    SchemaVersion='2.0'; CollectedAtUtc=(Get-Date).ToUniversalTime().ToString('o')
    SensitiveDetailsIncluded=[bool]$IncludeSensitiveDetails
    Capability=$cap; UsageStatus=$status; Coverage=$coverage
    EventEvidence=$evt; ScheduledTaskEvidence=$task; FileEvidence=$file
    Notes='Counts are bounded, task actions and file matches are candidates. No observation is not proof of compatibility. Log history is an estimate, not proof of continuous logging.'
}
$json = $result | ConvertTo-Json -Depth 9
if ($OutFile) {
    $full = [System.IO.Path]::GetFullPath($OutFile)
    if (-not (Test-Path -LiteralPath (Split-Path -Parent $full) -PathType Container)) { throw 'Output directory does not exist.' }
    [System.IO.File]::WriteAllText($full,$json,[System.Text.UTF8Encoding]::new($false))
}
$json

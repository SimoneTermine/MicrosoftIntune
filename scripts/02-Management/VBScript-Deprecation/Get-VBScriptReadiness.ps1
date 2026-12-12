#Requires -Version 5.1
<#
.SYNOPSIS
  Collects potential VBScript dependencies and native deprecation warnings.
.DESCRIPTION
  Read-only assessment. No output is proof that no dependency exists.
  Paths and event messages can contain personal or confidential information.
.EXAMPLE
  .\Get-VBScriptReadiness.ps1 -ScanPath 'C:\Scripts','C:\ProgramData\Company' -Days 30 -OutFile 'C:\Temp\VBScript-readiness.json'
#>
[CmdletBinding()]
param(
    [string[]]$ScanPath = @(),
    [ValidateRange(1,365)][int]$Days = 30,
    [ValidateRange(1,1000)][int]$MaxEvents = 100,
    [ValidateRange(1,50000)][int]$MaxFileMatches = 2000,
    [string]$OutFile
)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Windows is required.' }

$errorsFound = [System.Collections.Generic.List[string]]::new()
$files = [System.Collections.Generic.List[object]]::new()
$tasks = [System.Collections.Generic.List[object]]::new()
$events = [System.Collections.Generic.List[object]]::new()
$capability = @()
try {
    $capability = @(Get-WindowsCapability -Online -Name 'VBSCRIPT*' -ErrorAction Stop |
        Select-Object Name, State)
} catch { $errorsFound.Add("Capability query: $($_.Exception.Message)") }

# Only scan explicitly supplied locations. Do not sweep entire OS drives by default.
foreach ($path in $ScanPath) {
    if (-not (Test-Path -LiteralPath $path -PathType Container)) {
        $errorsFound.Add("Scan location missing: $path")
        continue
    }
    try {
        Get-ChildItem -LiteralPath $path -File -Recurse -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in @('.vbs', '.vbe', '.wsf', '.hta') } |
            Select-Object -First ([Math]::Max(0, $MaxFileMatches - $files.Count)) |
            ForEach-Object {
                $files.Add([pscustomobject]@{
                    Path = $_.FullName
                    Extension = $_.Extension
                    LengthBytes = $_.Length
                })
            }
        if ($files.Count -ge $MaxFileMatches) {
            $errorsFound.Add("File limit ($MaxFileMatches) reached; results incomplete.")
            break
        }
    } catch { $errorsFound.Add("Scanning $path : $($_.Exception.Message)") }
}

try {
    foreach ($task in (Get-ScheduledTask -ErrorAction Stop)) {
        foreach ($action in @($task.Actions)) {
            $command = "$( $action.Execute ) $( $action.Arguments )"
            if ($command -match '(?i)(?:\b(?:wscript|cscript)(?:\.exe)?\b|\.(?:vbs|vbe|wsf)\b)') {
                $tasks.Add([pscustomobject]@{
                    TaskPath = $task.TaskPath
                    TaskName = $task.TaskName
                    Execute = $action.Execute
                    Arguments = $action.Arguments
                })
            }
        }
    }
} catch { $errorsFound.Add("Scheduled tasks: $($_.Exception.Message)") }

# Microsoft documents this event in Windows 11 24H2 and later.
try {
    $filter = @{
        LogName = 'Application'
        ProviderName = 'VBScriptDeprecationAlert'
        Id = 4096
        StartTime = (Get-Date).AddDays(-$Days)
    }
    $raw = @(Get-WinEvent -FilterHashtable $filter -MaxEvents $MaxEvents -ErrorAction Stop)
    foreach ($event in $raw) {
        $events.Add([pscustomobject]@{
            TimeCreated = $event.TimeCreated.ToString('o')
            Provider = $event.ProviderName
            Id = $event.Id
            Message = $event.Message
        })
    }
} catch {
    # Get-WinEvent throws when no matching events exist: that's not a scan failure.
    if ($_.FullyQualifiedErrorId -notmatch 'NoMatchingEventsFound' -and $_.Exception.Message -notmatch 'No events were found') {
        $errorsFound.Add("Event log query: $($_.Exception.Message)")
    }
}
$result = [pscustomobject]@{
    ComputerName = $env:COMPUTERNAME
    CollectedAtUtc = (Get-Date).ToUniversalTime().ToString('o')
    Capabilities = @($capability)
    ObservedVBScriptWarnings = @($events)
    ScheduledTaskCandidates = @($tasks)
    FileCandidates = @($files)
    Summary = [pscustomobject]@{
        WarningCount = $events.Count
        TaskCandidateCount = $tasks.Count
        FileCandidateCount = $files.Count
        Completeness = if ($errorsFound.Count) { 'Partial' } else { 'LimitedByDesign' }
    }
    Notes = 'Candidates are not proof of execution. Absence of warnings is not proof of safety. Assess applications and GPO/scripts separately.'
    Warnings = @($errorsFound)
}
$json = $result | ConvertTo-Json -Depth 7
if ($OutFile) {
    $full = [System.IO.Path]::GetFullPath($OutFile)
    $parent = Split-Path -Parent $full
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { throw "Output directory does not exist: $parent" }
    [System.IO.File]::WriteAllText($full, $json, [System.Text.UTF8Encoding]::new($false))
}
$json

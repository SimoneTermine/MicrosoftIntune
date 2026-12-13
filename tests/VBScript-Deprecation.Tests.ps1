# Pester 5; parser checks plus pure classification tests. Run on a Windows lab host.
BeforeAll {
    $base = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/02-Management/VBScript-Deprecation'
    $usage = Join-Path $base 'Detect-VBScriptUsage.ps1'
    $inventory = Join-Path $base 'Get-VBScriptReadiness.ps1'
    $files = @(Get-ChildItem -LiteralPath $base -Filter '*.ps1')
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($usage,[ref]$tokens,[ref]$errors)
    if (@($errors).Count -gt 0) { throw ('Detection parser errors: ' + ($errors.Message -join '; ')) }
    foreach ($fn in $ast.FindAll({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst]},$false)) {
        . ([scriptblock]::Create($fn.Extent.Text))
    }
    $tokens = $null; $errors = $null
    $inventoryAst = [System.Management.Automation.Language.Parser]::ParseFile($inventory,[ref]$tokens,[ref]$errors)
    if (@($errors).Count -gt 0) { throw ('Inventory parser errors: ' + ($errors.Message -join '; ')) }
    $payloadFn = $inventoryAst.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Get-VbsEventPayload'},$true)
    if ($null -eq $payloadFn) { throw 'Event payload parser not found.' }
    . ([scriptblock]::Create($payloadFn.Extent.Text))
}
Describe 'VBScript readiness toolkit' {
    It 'parses all five scripts without syntax errors' {
        $files.Count | Should -Be 5
        foreach ($file in $files) {
            $tokens=$null; $errors=$null
            $null=[System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
            @($errors).Count | Should -Be 0 -Because $file.Name
        }
    }
    BeforeEach {
        $evt=[pscustomobject]@{ObservedEvents=0;Query='OK';Provider='Registered';History='WindowAvailable';Truncated=$false}
        $task=[pscustomobject]@{CandidateActions=0;Coverage='OK'}
        $cap=[pscustomobject]@{State='Installed'}
    }
    It 'classifies no observation without claiming readiness' { Get-VbsUsageStatus $evt $task | Should -Be 'NotObserved' }
    It 'keeps positive native evidence despite incomplete history' {
        $evt.ObservedEvents=2; $evt.History='ShortHistory'
        Get-VbsUsageStatus $evt $task | Should -Be 'Detected'
        Get-VbsCoverage $evt $task $cap | Should -Be 'Limited'
    }
    It 'marks candidate task actions separately' { $task.CandidateActions=2; Get-VbsUsageStatus $evt $task | Should -Be 'PotentialDependency' }
    It 'marks optional file candidates separately' { Get-VbsUsageStatus $evt $task 1 | Should -Be 'PotentialDependency' }
    It 'does not treat an unverified provider as zero usage' { $evt.Provider='Unverified'; Get-VbsUsageStatus $evt $task | Should -Be 'Unknown' }
    It 'recognizes observed events even when provider enumeration fails' {
        $evt.ObservedEvents=2
        $evt.Provider=Get-VbsProviderState -Provider 'Unverified' -ObservedEvents 2
        $evt.Provider | Should -Be 'ObservedInLog'
        Get-VbsUsageStatus $evt $task | Should -Be 'Detected'
        Get-VbsCoverage $evt $task $cap | Should -Be 'AvailableWithinScope'
        $evt.History='ShortHistory'
        Get-VbsCoverage $evt $task $cap | Should -Be 'Limited'
    }
    It 'does not infer provider availability from an empty query' {
        Get-VbsProviderState -Provider 'Unverified' -ObservedEvents 0 | Should -Be 'Unverified'
        Get-VbsProviderState -Provider 'Registered' -ObservedEvents 2 | Should -Be 'Registered'
    }
    It 'extracts unnamed event payload fields and preserves inner quotes' {
        [xml]$xml = '<Event xmlns="http://schemas.microsoft.com/win/2004/08/events/event"><EventData><Data>Example warning.</Data><Data>ProcessName = "wscript.exe"</Data><Data>ProcessTree = "wscript.exe;explorer.exe"</Data><Data>CallStack = "vbscript.dll+0x100"</Data><Data>ProcessTreeEnhanced = "wscript.exe("example.vbs");explorer.exe"</Data></EventData></Event>'
        $p=Get-VbsEventPayload -Xml $xml
        $p.Fields.ProcessName | Should -Be 'wscript.exe'
        $p.Fields.ProcessTree | Should -Be 'wscript.exe;explorer.exe'
        $p.Fields.CallStack | Should -Be 'vbscript.dll+0x100'
        $p.Fields.ProcessTreeEnhanced | Should -Be 'wscript.exe("example.vbs");explorer.exe'
        $p.WarningText | Should -Be 'Example warning.'
    }
    It 'extracts named fields and prefers them over text fallback' {
        [xml]$xml='<Event xmlns="http://schemas.microsoft.com/win/2004/08/events/event"><EventData><Data Name="ProcessName">cscript.exe</Data><Data>ProcessName = "other.exe"</Data><Data Name="CallStack">example.dll</Data></EventData></Event>'
        $p=Get-VbsEventPayload -Xml $xml
        $p.Fields.ProcessName | Should -Be 'cscript.exe'
        $p.Fields.CallStack | Should -Be 'example.dll'
    }
    It 'does not treat a failed query as zero usage' { $evt.Query='Failed'; $evt.ObservedEvents=$null; Get-VbsUsageStatus $evt $task | Should -Be 'Unknown' }
    It 'reports short log history' { $evt.History='ShortHistory'; Get-VbsUsageStatus $evt $task | Should -Be 'Unknown' }
    It 'reports failed or partial task collection' { $task.Coverage='FailedOrPartial'; Get-VbsUsageStatus $evt $task | Should -Be 'Unknown' }
    It 'flags truncated counts' { $evt.Truncated=$true; Get-VbsCoverage $evt $task $cap | Should -Be 'Limited' }
    It 'flags uncertain FOD even if event evidence is available' { $cap.State='NotFound'; Get-VbsCoverage $evt $task $cap | Should -Be 'Limited' }
    It 'has no file scan or detailed message access in Intune usage script' {
        $content=Get-Content -LiteralPath $usage -Raw
        $content | Should -Not -Match '(?i)IncludeSensitiveDetails|\.Message\b|\.ToXml\(|Get-ChildItem|WriteAllText|COMPUTERNAME'
        $content | Should -Match 'VBScriptDeprecationAlert'
        $content | Should -Match '4096'
    }
    It 'requires explicit opt-in for local disk scan and details' {
        $content=Get-Content -LiteralPath $inventory -Raw
        $content | Should -Match '\[string\[\]\]\$ScanPath = @\(\)'
        $content | Should -Match '\[switch\]\$IncludeSensitiveDetails'
    }
    It 'requires mutation gates and never reboots automatically' {
        foreach ($name in @('Remove-VBScriptCapability.ps1','Restore-VBScriptCapability.ps1')) {
            $content=Get-Content -LiteralPath (Join-Path $base $name) -Raw
            $content | Should -Match '\[switch\]\$Execute'
            $content | Should -Match 'ShouldProcess'
            $content | Should -Match 'Read-Host'
            $content | Should -Match 'IsSystem'
            $content | Should -Not -Match '(?im)^\s*(Restart-Computer|shutdown\.exe)\b'
        }
    }
}

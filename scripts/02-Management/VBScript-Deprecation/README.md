# VBScript deprecation readiness toolkit — revision 2

Independent Endpoint Ninja scripts for Windows 11 24H2 and later. No readiness certification; check target build and event availability. Requires elevated 64-bit Windows PowerShell 5.1 on a Windows client. No Graph or external modules. JSON schema 2.0 changes the original export; do not assume backward compatibility.

| Script | Function | Changes |
|---|---|---|
| Get-VBScriptReadiness.ps1 | Local JSON inventory: FOD, 4096, candidate task actions, optional paths, coverage | No OS changes; optional output file |
| Detect-VBScriptUsage.ps1 | Standalone detection-only Intune package; bounded counts and coverage | No |
| Detect-VBScriptCapability.ps1 | Separate FOD query | No |
| Remove-VBScriptCapability.ps1 | Isolated interactive pilot only | Explicit -Execute + typed REMOVE |
| Restore-VBScriptCapability.ps1 | Isolated interactive pilot only | Explicit -Execute + typed RESTORE |

## Local inventory

```powershell
New-Item -ItemType Directory -Path C:\Temp -Force | Out-Null
.\Get-VBScriptReadiness.ps1 -Days 30 -MaxEvents 1000 -ScanPath 'C:\Temp' -OutFile 'C:\Temp\VBScript-readiness.json'
.\Get-VBScriptReadiness.ps1 -Days 30 -IncludeSensitiveDetails -OutFile 'C:\Temp\VBScript-local-detail.json'
```

No disk scan without -ScanPath. Use narrow directories and avoid overlapping paths (counts are matches, not unique files). MaxFileMatches bounds results, not traversal time. When the result cap is exceeded or a missing/inaccessible path is observed, coverage is Partial. OutFile writes/overwrites the specified file, parent must exist. Without OutFile JSON goes to console. Only opt in to IncludeSensitiveDetails locally in a protected environment: named XML fields or unnamed Data elements with labelled text (ProcessName, ProcessTree, ProcessTreeEnhanced, CallStack), message fallback, paths and task arguments may reveal confidential/personal information. Never upload that output to Intune or GitHub. Default JSON omits these details, but is not guaranteed anonymous. An event count at the cap is a lower bound when Truncated=True. History uses the oldest retained Application log record and does not prove continuous collection. Provider enumeration is checked independently. Registered means enumerable; ObservedInLog means at least one matching event was retrieved despite enumeration failure; Unverified means neither was established. Positive XPath evidence avoids limiting coverage solely on enumeration failure. With no events and an unverified provider, coverage remains limited. The formatted Message property can be empty even when XML EventData contains details. Event messages are not read by the Intune script.

## Intune

Create a detection-only Remediations package for Detect-VBScriptUsage.ps1; no remediation attached. Run using logged-on credentials: No; 64-bit PowerShell: Yes; signature checking according to trusted signing policy. Target licensed pilot devices, daily schedule to start. Edit Days/MaxEvents defaults before upload if needed. Output is a short semicolon-separated line. No identifiers, event messages, raw paths or arguments returned. `Detected` means at least one native warning in the retained window; `PotentialDependency` means candidate task action(s) (or optional local files); `NotObserved` means no signal within the queried scope; `Unknown` indicates insufficient evidence. Positive evidence wins even if coverage is Limited. `AvailableWithinScope` is not full coverage. Exit 1 flags review (including incomplete coverage), exit 0 only for NotObserved with AvailableWithinScope. Intune's issue count is therefore not a count of confirmed dependencies. Never pair either detection script with Restore-VBScriptCapability.ps1. Separate capability detection: 0 Installed, 1 NotPresent, 2 any other state; inspect output; exit 2 must not be interpreted as readiness. NotFound is not proof of permanent removal. For usage reports export CSV; use WEF or Defender for Endpoint for longer-term centralized evidence. The supplied KQL and WEF XML are examples requiring configured telemetry/subscriptions and appropriate access; they are not deployment packages.

## Isolated VM / pilot compatibility test

Create a checkpoint and verify a compatible FOD source and rollback path before any change. Use an elevated interactive non-SYSTEM session. `-Execute` and a typed confirmation are required; ShouldProcess additionally prompts by default (can be suppressed via -Confirm:$false, but typed confirmation remains). -WhatIf suppresses the change. These safeguards are not a security boundary or proof of nonproduction use. Neither script forces a reboot. Only Installed -> remove and NotPresent -> restore are allowed. Unknown/intermediate states stop. Do not deploy unattended.

```powershell
.\Remove-VBScriptCapability.ps1
.\Remove-VBScriptCapability.ps1 -Execute -WhatIf
.\Remove-VBScriptCapability.ps1 -Execute
.\Restore-VBScriptCapability.ps1 -Execute
# Optional offline source matching OS release, architecture and language:
.\Restore-VBScriptCapability.ps1 -Execute -Source 'D:\LanguagesAndOptionalFeatures' -LimitAccess
```

Review RestartNeeded, restart manually if needed, requery capability and repeat workload tests. If the FOD is not offered, the scripts stop. Restoration may require Windows Update or a compatible source; do not assume success. Existing FOD removal does not exactly simulate a future OS build.

## Validation

Validation completed on 13 December 2026 for the local inventory and detection-only Intune workflows described below. The toolkit is an assessment aid, not a certification of application compatibility or upgrade readiness.

### Automated tests

All 18 VBScript toolkit Pester tests passed on Windows PowerShell 5.1 with Pester 5.9.1 in [GitHub Actions run #8](https://github.com/SimoneTermine/MicrosoftIntune/actions/runs/49135791842). These tests cover script parsing, evidence classification, event payload parsing, privacy-related static checks and the presence of mutation safeguards. They do not execute actual DISM removal or restoration.

### Local Windows assessment

Lab environment: Windows 11 Enterprise 25H2, build 26200.10251, elevated 64-bit Windows PowerShell 5.1, with the VBScript Feature on Demand installed.

| Check | Observed result |
|---|---|
| VBScript execution | Successful using cscript.exe and wscript.exe |
| Native event collection | Two Application events (VBScriptDeprecationAlert, ID 4096) retrieved via XPath |
| Provider enumeration | Provider not enumerable; Provider=ObservedInLog |
| Formatted event message | Empty; XML EventData still available |
| Standard JSON inventory | UsageStatus=Detected; Coverage=AvailableWithinScope; ObservedEvents=2; CandidateFiles=1 |
| Detailed JSON inventory | ProcessName, ProcessTree, ProcessTreeEnhanced and CallStack extracted for both events |
| Default output privacy | Detailed event payloads, paths and task arguments omitted from the standard report |
| Local usage detection | UsageStatus=Detected; ObservedEvents=2; exit code 1 |

### Microsoft Intune Remediations

The standalone usage detection was deployed as a detection-only script package using SYSTEM and 64-bit PowerShell. Two results were observed on the same pilot device before and after executing a VBScript test:

| Indicator | Before execution | After execution |
|---|---|---|
| UsageStatus | Unknown | Detected |
| CapabilityState | Installed | Installed |
| ObservedEvents | 0 | 1 |
| Provider | Unverified | ObservedInLog |
| History | ShortHistory | ShortHistory |
| Coverage | Limited | Limited |
| Detection status | With issues | With issues |
| Remediation status | Not run | Not run |

The positive event evidence was detected despite limited log history. The Intune status With issues is expected in both scenarios and does not by itself establish actual VBScript usage. No remediation script was attached.

### Validation boundaries

- Actual removal and restoration of the VBScript Feature on Demand using Remove-VBScriptCapability.ps1 and Restore-VBScriptCapability.ps1 have not been tested operationally. The scripts remain lab-only helpers; verify rollback and source availability before use.
- The separate capability detection script has automated syntax coverage; its exit-code behavior was not independently exercised in the lab. The capability query was exercised by the local inventory and usage detection.
- The supplied Advanced Hunting, Sysmon and WEF examples have not been validated against live telemetry or a configured collector in this lab. Intune CSV export was not part of this validation.
- NotObserved and AvailableWithinScope do not establish absence of dependencies, uninterrupted logging or compatibility with a future Windows release. Validate representative application workflows and target builds before broad deployment.

For additional tests, see [LAB-VALIDATION.md](LAB-VALIDATION.md) and run the suite at repository root:

```powershell
Invoke-Pester -Path 'tests/VBScript-Deprecation.Tests.ps1' -Output Detailed
```

Sources: [Windows message center](https://learn.microsoft.com/en-us/windows/release-health/windows-message-center), [timeline](https://techcommunity.microsoft.com/blog/windows-itpro-blog/vbscript-deprecation-timelines-and-next-steps/4148301), [detection methods](https://techcommunity.microsoft.com/blog/windows-itpro-blog/vbscript-deprecation-detection-strategies-for-windows/4414325), [Intune Remediations](https://learn.microsoft.com/en-us/intune/device-management/tools/deploy-remediations), [Features on Demand](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/features-on-demand-v2--capabilities?view=windows-11).

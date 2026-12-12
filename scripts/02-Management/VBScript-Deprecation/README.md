# VBScript deprecation readiness toolkit

Read-only inventory and **explicitly gated** lab/pilot tools for Windows 11 VBScript deprecation. Developed for Endpoint Ninja; repository destination: `scripts/02-Management/VBScript-Deprecation`.

## Files

| File | Purpose | Changes Windows? |
| --- | --- | --- |
| `Get-VBScriptReadiness.ps1` | Inventories native Event ID 4096, candidate scheduled tasks, optional script paths, VBScript FOD | No |
| `Detect-VBScriptCapability.ps1` | Determines FOD status; exit 0 installed / 1 absent / 2 unknown | No |
| `Remove-VBScriptCapability.ps1` | Pilot-only removal of the VBScript FOD | Only with `-Execute` + confirmation |
| `Restore-VBScriptCapability.ps1` | Pilot-only restoration of the FOD | Only with `-Execute` + confirmation |

## Usage

```powershell
.\Get-VBScriptReadiness.ps1 -Days 30 -ScanPath 'C:\Scripts','C:\ProgramData\Contoso' -OutFile 'C:\Temp\VBScript-readiness.json'
.\Detect-VBScriptCapability.ps1
.\Remove-VBScriptCapability.ps1              # dry-run
.\Remove-VBScriptCapability.ps1 -Execute     # lab/pilot only; prompts
.\Restore-VBScriptCapability.ps1 -Execute    # lab/pilot only; prompts
```

Requires Windows PowerShell 5.1 or later on a supported Windows image. Administrative rights are necessary for the capability management commands and may be required to access all logs and tasks. No external modules, Graph permissions or client secret are needed. File scanning has no default directories: specify `-ScanPath` to opt in. Results from `Get-VBScriptReadiness.ps1` are JSON. Review paths, task arguments and event messages before sharing: they may contain sensitive details.

## Interpretation and limitations

* Native source `VBScriptDeprecationAlert`, Application Event ID `4096`, is documented for Windows client releases beginning in 2024. Events can be throttled; an empty log **does not** prove the device has no dependency.
* A script file or a task action is only a **candidate**. Scripts embedded in MSI packages, enterprise apps, Group Policy or undocumented execution paths require additional testing. The script does not read all MSI, GPO or registry contents.
* Disabling/removing an existing FOD in a pilot is a *compatibility experiment*, not a perfect simulation of a new Windows build. Test rollback and capability source availability first.
* `Detect-VBScriptCapability.ps1` is **not a safe auto-remediation policy**. With Intune Remediations, exit 1 triggers an associated remediation script. Never attach `Restore-VBScriptCapability.ps1` as the remediation unless the deployment has been explicitly approved, scoped, signed as needed, and tested.
* If Intune runs scripts in a noninteractive SYSTEM context, the mutation scripts' confirmation gate prevents unattended changes. They are intentionally unsuitable for unattended mass deployment.
* Collection uses read-only cmdlets. The file query may take time in large opted-in directories; use narrow paths and the `-MaxFileMatches` limit.

## Suggested test workflow

1. Execute inventory on one representative Windows 11 24H2+ pilot computer.
2. Exercise business applications and scheduled tasks; allow time for Event ID 4096 warnings and inspect `ProcessName`, `ProcessTreeEnhanced`, and `CallStack`.
3. Correlate candidate files/tasks with application owners and deployment systems.
4. Snapshot the lab or prepare a rollback path, use the dry-run then `-Execute` on a pilot only.
5. Re-run representative workloads; restore the FOD only if supported and necessary during the migration.

## Sources

* [Microsoft: VBScript deprecation FAQs (11 Dec 2026)](https://techcommunity.microsoft.com/blog/windows-itpro-blog/vbscript-deprecation-frequently-asked-questions/4581478)
* [Microsoft: deprecated features for Windows client](https://learn.microsoft.com/en-us/windows/whats-new/deprecated-features)
* [Microsoft: Intune Remediations](https://learn.microsoft.com/en-us/intune/device-management/tools/deploy-remediations)
* [Microsoft: DISM capabilities](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism-capabilities-package-servicing-command-line-options)

**Validation status:** Source-reviewed and statically checked. Windows execution and Pester testing are still required before public production use.

# Piano di collaudo — VBScript readiness toolkit rev. 2

Stato iniziale: **non eseguito**. Registrare build, edizione, architettura, versione IME, esito e data. Usare una VM Windows 11 24H2 o successiva aggiornata, isolata e con checkpoint; Windows PowerShell 5.1 a 64 bit elevata. Verificare che VBScript sia disponibile. Nessun test deve essere svolto direttamente su un endpoint di produzione.

## 1. Parser e Pester

Da root repo (o root di questo pacchetto):

```powershell
Install-Module Pester -RequiredVersion 5.9.1 -Scope CurrentUser
Import-Module Pester -RequiredVersion 5.9.1
Invoke-Pester -Path .\tests\VBScript-Deprecation.Tests.ps1 -CI -Output Detailed
```

## 2. Eventi e JSON

```powershell
New-Item -ItemType Directory -Path C:\Temp -Force | Out-Null
'WScript.Echo "VBScript lab test"' | Set-Content C:\Temp\VBScript-Lab.vbs -Encoding ASCII
cscript.exe //nologo C:\Temp\VBScript-Lab.vbs
Get-WinEvent -LogName Application -FilterXPath "*[System[Provider[@Name='VBScriptDeprecationAlert'] and EventID=4096 and TimeCreated[timediff(@SystemTime) <= 86400000]]]" -ErrorAction Stop
.\Get-VBScriptReadiness.ps1 -Days 30 -ScanPath C:\Temp -OutFile C:\Temp\VBScript-readiness.json
$r=Get-Content C:\Temp\VBScript-readiness.json -Raw | ConvertFrom-Json
$r | Select-Object UsageStatus,Coverage
$r.EventEvidence | Select-Object Query,Provider,History,Truncated,ObservedEvents
$r.FileEvidence | Select-Object CandidateFiles,Coverage,Truncated
```

- Se XPath restituisce eventi mentre ListProvider fallisce, attendersi ObservedInLog; senza eventi e con provider non enumerabile, Unverified. Message può essere vuoto: verificare ToXml() e i campi Data, inclusi quelli senza attributo Name. Non pubblicare identificativi o payload reali.
- Se l'evento non viene scritto, verificare build, provider, stato del registro, throttling e test precedenti; non inventare screenshot né usare eventi sintetici come risultato reale. Confrontare contatori e messaggi con Event Viewer.
- Eseguire senza ScanPath: FileEvidence.Coverage=NotRequested. Con cartella inesistente: Partial. Con almeno due file candidati e MaxFileMatches=1: Truncated=True. Controllare che i dettagli siano vuoti per default. Con IncludeSensitiveDetails verificare eventuali campi XML; non esportare evidenze reali in pubblico.
- Con più di un evento effettivo nella finestra, MaxEvents=1 deve indicare Truncated=True. Non cancellare i log per creare casi negativi: usare una VM separata o i mock Pester. Verificare un dispositivo con cronologia troppo breve/provider non verificato e un accesso non elevato; nessun esito dovrebbe implicare readiness.

## 3. Detection

```powershell
powershell.exe -NoProfile -File .\Detect-VBScriptUsage.ps1
$LASTEXITCODE
powershell.exe -NoProfile -File .\Detect-VBScriptCapability.ps1
$LASTEXITCODE
```

Con warning nativo: Detected/exit 1; con sole azioni candidate: PotentialDependency/exit 1; con lacune: Unknown oppure esito positivo con Limited/exit 1; NotObserved con AvailableWithinScope: exit 0. Output senza identificativi, percorsi, messaggi, argomenti; inferiore a 2048 caratteri. Provare anche tramite IME su gruppo pilota, SYSTEM, 64 bit, nessuna remediation. Verificare export CSV e report, device non ancora raggiunti o senza output da distinguere dagli esiti negativi. I codici della detection capability sono separati: 0 Installed; 1 NotPresent; 2 altro/errore.

## 4. Mutation, rollback

Con checkpoint, verificare sorgente compatibile. Provare dry-run, -Execute -WhatIf, annullamento al prompt, rifiuto del contesto SYSTEM. Confermare che lo stato resti invariato. Eseguire Remove in sessione interattiva, confermare ShouldProcess e digitare REMOVE. Rispettare RestartNeeded; rieseguire la verifica e il test cscript, poi applicazioni, MSI install/upgrade/uninstall, task, logon, macro. Eseguire Restore, digitare RESTORE; verificare stato e test dopo eventuale riavvio. Se si usa -Source/-LimitAccess, testare media compatibile e percorso. Non forzare reboot e non testare rimozione in produzione.

## 5. Telemetria centralizzata

Eseguire la query KQL solo in Defender XDR con MDE e dati DeviceImageLoadEvents disponibili; confrontare un dispositivo noto e un dispositivo non onboarded. Per WEF importare il filtro XML in una sottoscrizione esistente o di laboratorio, verificare ForwardedEvents, stato delle sorgenti e retention. Per Sysmon integrare il filtro ImageLoad nella configurazione esistente, testare volume e correlare ProcessGuid con Event ID 1.

## Criterio di pubblicazione

Pubblicare solo dopo parser, Pester, test locale e almeno una detection Intune eseguiti con successo; documentare gli esiti e aggiornare README/stato di validazione, eventuali limiti e screenshot. Il test di una rimozione non garantisce compatibilità futura.

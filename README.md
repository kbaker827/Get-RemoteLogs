# Get-RemoteLogs

[![Buy Me a Coffee](https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png)](https://buymeacoffee.com/goofoo)

A PowerShell script that remotely pulls **System** and **Application** Windows Event Logs from one or more machines over WinRM, saving both a native `.evtx` file and a `.csv` summary for each log per host.

---

## Features

- Pulls System and Application logs from multiple remote computers in one run
- Exports a proper `.evtx` (openable in Windows Event Viewer) **and** a `.csv` summary per log
- Timestamped output folders keep each collection run isolated
- Supports alternate credentials for environments where pass-through auth isn't available
- Configurable event cap (`-MaxEvents`) to control CSV size
- Cleans up temporary files on remote machines after transfer
- Prints a per-host/per-log summary table at the end

---

## Prerequisites

| Requirement | Details |
|---|---|
| PowerShell 5.1+ | Already present on Windows 10/11 and Server 2016+ |
| WinRM enabled on targets | Run `Enable-PSRemoting -Force` as admin on each remote machine |
| Admin rights on targets | The running account (or `-Credential`) needs local admin on each target |
| Network reachability | Ports **5985** (HTTP) or **5986** (HTTPS) open between collector and targets |

---

## Usage

```powershell
# Prompt for computer names interactively
.\Get-RemoteLogs.ps1

# Pass one or more names directly
.\Get-RemoteLogs.ps1 -ComputerName Server01, Server02

# Use alternate credentials
.\Get-RemoteLogs.ps1 -ComputerName Server01 -Credential (Get-Credential)

# Custom output path and pull all events (no cap)
.\Get-RemoteLogs.ps1 -ComputerName Server01 -MaxEvents 0 -OutputPath D:\Audit
```

---

## Parameters

| Parameter | Type | Default | Description |
|---|---|---|---|
| `-ComputerName` | `string[]` | *(prompted)* | One or more remote hostnames or IP addresses |
| `-OutputPath` | `string` | `.\LogCollection` | Root folder where collected logs are saved |
| `-MaxEvents` | `int` | `5000` | Max events per log in the CSV. `0` = no limit |
| `-Credential` | `PSCredential` | *(current user)* | Alternate credentials for remote connections |

---

## Output Structure

```
LogCollection\
  20260513_143022\
    Server01\
      Server01_System_20260513_143022.evtx
      Server01_System_20260513_143022.csv
      Server01_Application_20260513_143022.evtx
      Server01_Application_20260513_143022.csv
    Server02\
      Server02_System_20260513_143022.evtx
      ...
```

Each CSV contains: `TimeCreated`, `Id`, `LevelDisplayName`, `ProviderName`, `Message`.

---

## Quick WinRM Setup (on each remote target)

```powershell
# Run as Administrator on the remote machine
Enable-PSRemoting -Force

# If the machine is on a public network profile, also run:
Set-NetConnectionProfile -NetworkCategory Private
```

To verify connectivity from the collector:

```powershell
Test-WSMan -ComputerName Server01
```

---

## License

MIT

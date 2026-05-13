#Requires -Version 5.1
<#
.SYNOPSIS
    Pulls System and Application event logs from remote Windows machines via WinRM.

.DESCRIPTION
    Exports both .evtx files and CSV summaries of the System and Application
    event logs from one or more remote computers. Output is organized under a
    timestamped folder per run.

.PARAMETER ComputerName
    One or more remote hostnames or IP addresses. If omitted you will be prompted.

.PARAMETER OutputPath
    Root folder where collected logs are saved. Defaults to .\LogCollection.

.PARAMETER MaxEvents
    Maximum number of events to include in the CSV per log per computer.
    0 = all events (can be very large). Defaults to 5000.

.PARAMETER Credential
    PSCredential to use for all remote connections. If omitted, the current
    Windows identity is used (pass-through).

.EXAMPLE
    .\Get-RemoteLogs.ps1 -ComputerName Server01, Server02

.EXAMPLE
    .\Get-RemoteLogs.ps1 -ComputerName Server01 -MaxEvents 0 -OutputPath C:\Logs
#>

[CmdletBinding()]
param (
    [Parameter(Position = 0)]
    [string[]] $ComputerName,

    [string] $OutputPath = '.\LogCollection',

    [ValidateRange(0, [int]::MaxValue)]
    [int] $MaxEvents = 5000,

    [System.Management.Automation.PSCredential] $Credential
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ── Prompt if no computers supplied ──────────────────────────────────────────
if (-not $ComputerName) {
    $raw = Read-Host 'Enter one or more computer names (comma-separated)'
    $ComputerName = $raw -split '\s*,\s*' | Where-Object { $_ -ne '' }
    if (-not $ComputerName) { throw 'No computer names provided.' }
}

# ── Prepare output root ───────────────────────────────────────────────────────
$stamp      = Get-Date -Format 'yyyyMMdd_HHmmss'
$resolvedOutput = Resolve-Path $OutputPath -ErrorAction SilentlyContinue
if (-not $resolvedOutput) { $resolvedOutput = $OutputPath }
$runFolder  = Join-Path $resolvedOutput $stamp
New-Item -ItemType Directory -Path $runFolder -Force | Out-Null

$logNames = 'System', 'Application'

# ── Remote export helper (runs inside the remote session) ─────────────────────
$remoteExportScript = {
    param ([string] $LogName, [string] $TempEvtx)

    $tempDir = Split-Path $TempEvtx
    if (-not (Test-Path $tempDir)) { New-Item -ItemType Directory -Path $tempDir -Force | Out-Null }

    # wevtutil exports a proper .evtx without requiring admin on the EVTX folder
    $result = wevtutil epl $LogName $TempEvtx 2>&1
    if ($LASTEXITCODE -ne 0) { throw "wevtutil failed for '$LogName': $result" }
}

# ── Summary tracking ──────────────────────────────────────────────────────────
$summary = [System.Collections.Generic.List[PSCustomObject]]::new()

foreach ($computer in $ComputerName) {
    Write-Host "`n[$computer] Connecting..." -ForegroundColor Cyan

    $sessionParams = @{ ComputerName = $computer; ErrorAction = 'Stop' }
    if ($Credential) { $sessionParams['Credential'] = $Credential }

    try {
        $session = New-PSSession @sessionParams
    }
    catch {
        Write-Warning "[$computer] Could not open session: $_"
        $summary.Add([PSCustomObject]@{
            Computer = $computer; Log = 'N/A'; Status = 'SESSION FAILED'; Message = "$_"
        })
        continue
    }

    $computerFolder = Join-Path $runFolder $computer
    New-Item -ItemType Directory -Path $computerFolder -Force | Out-Null

    foreach ($logName in $logNames) {
        Write-Host "  [$computer] Exporting $logName log..." -NoNewline

        $tempRemotePath = "C:\Windows\Temp\LogPull_$($stamp)_$($logName).evtx"
        $localEvtx      = Join-Path $computerFolder "$($computer)_$($logName)_$($stamp).evtx"
        $localCsv       = Join-Path $computerFolder "$($computer)_$($logName)_$($stamp).csv"

        try {
            # 1. Export .evtx on the remote machine
            Invoke-Command -Session $session -ScriptBlock $remoteExportScript `
                           -ArgumentList $logName, $tempRemotePath

            # 2. Copy .evtx back locally
            Copy-Item -FromSession $session -Path $tempRemotePath -Destination $localEvtx -Force

            # 3. Clean up the temp file on the remote machine
            Invoke-Command -Session $session -ScriptBlock {
                param($p) Remove-Item $p -Force -ErrorAction SilentlyContinue
            } -ArgumentList $tempRemotePath

            # 4. Build CSV from the local .evtx
            $getParams = @{
                Path        = $localEvtx
                ErrorAction = 'Stop'
            }
            if ($MaxEvents -gt 0) { $getParams['MaxEvents'] = $MaxEvents }

            Get-WinEvent @getParams |
                Select-Object TimeCreated, Id, LevelDisplayName, ProviderName, Message |
                Export-Csv -Path $localCsv -NoTypeInformation -Encoding UTF8

            $eventCount = (Import-Csv $localCsv).Count
            Write-Host " $eventCount events" -ForegroundColor Green

            $summary.Add([PSCustomObject]@{
                Computer = $computer
                Log      = $logName
                Status   = 'OK'
                Events   = $eventCount
                Evtx     = $localEvtx
                Csv      = $localCsv
            })
        }
        catch {
            Write-Host ' FAILED' -ForegroundColor Red
            Write-Warning "  [$computer][$logName] $_"
            $summary.Add([PSCustomObject]@{
                Computer = $computer; Log = $logName; Status = 'FAILED'; Message = "$_"
            })
        }
    }

    Remove-PSSession $session
}

# ── Print summary ─────────────────────────────────────────────────────────────
Write-Host "`n─── Summary ─────────────────────────────────────────────────────" -ForegroundColor Yellow
$summary | Format-Table -AutoSize
Write-Host "Output folder: $runFolder" -ForegroundColor Yellow

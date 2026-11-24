<#
.SYNOPSIS
    ProofRail Windows Multi-Process Development Runner and Orchestrator.

.DESCRIPTION
    Launches, stops, and verifies the ProofRail polyglot services:
    - Python Forensics Compute Worker (port :8000)
    - Rust Axum Core Gateway & Ed25519 Engine (port :4000)
    - Flutter Lender Command Dashboard (Desktop Native / Web)
    - Kotlin Borrower Android App build & test suite

.EXAMPLE
    .\scripts\dev.ps1                      # Start core services (Forensics + Gateway)
    .\scripts\dev.ps1 -Dashboard           # Start services + Flutter Dashboard
    .\scripts\dev.ps1 -Action stop         # Stop background services
    .\scripts\dev.ps1 -Action test         # Run unit tests across all 4 languages
    .\scripts\dev.ps1 -Action verify       # Run live E2E pipeline verification suite
    .\scripts\dev.ps1 -Action status       # Check service health and port statuses
#>

[CmdletBinding(DefaultParameterSetName = "Default")]
param(
    [Parameter(Position = 0)]
    [ValidateSet("start", "stop", "test", "verify", "e2e", "status", "dashboard", "help")]
    [string]$Action = "start",

    [switch]$Dashboard,
    [switch]$ServicesOnly,
    [switch]$Stop,
    [switch]$Test,
    [switch]$Verify,
    [switch]$Status,
    [switch]$Help
)

$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $PSScriptRoot

# Resolve tool paths
$PythonExe = Join-Path $RootDir "services\forensics\.venv\Scripts\python.exe"
if (-not (Test-Path $PythonExe)) {
    $PythonExe = (Get-Command python.exe -ErrorAction SilentlyContinue).Source
}

$CargoExe = Join-Path $HOME ".cargo\bin\cargo.exe"
if (-not (Test-Path $CargoExe)) {
    $CargoExe = (Get-Command cargo.exe -ErrorAction SilentlyContinue).Source
}

$FlutterExe = "C:\src\flutter\bin\flutter.bat"
if (-not (Test-Path $FlutterExe)) {
    $FlutterCmd = Get-Command flutter.bat -ErrorAction SilentlyContinue
    if ($FlutterCmd) { $FlutterExe = $FlutterCmd.Source }
}

# Resolve Gateway binary (pre-built or cargo run)
$GatewayTarget = Join-Path $RootDir "services\gateway\target\debug\proofrail-gateway.exe"

# Handle switch flags mapped to actions
if ($Stop)     { $Action = "stop" }
if ($Test)     { $Action = "test" }
if ($Verify)   { $Action = "verify" }
if ($Status)   { $Action = "status" }
if ($Help)     { $Action = "help" }
if ($Dashboard -and $Action -eq "start") { $LaunchDashboard = $true } else { $LaunchDashboard = $false }

function Write-Banner {
    param([string]$Text, [string]$Color = "Cyan")
    Write-Host ""
    Write-Host ("=" * 76) -ForegroundColor $Color
    Write-Host "  $Text" -ForegroundColor $Color
    Write-Host ("=" * 76) -ForegroundColor $Color
}

function Write-Step {
    param([string]$Icon, [string]$Text, [string]$Color = "White")
    Write-Host "  $Icon $Text" -ForegroundColor $Color
}

function Test-HttpEndpoint {
    param([string]$Url, [int]$TimeoutSec = 1)
    try {
        $req = [System.Net.WebRequest]::Create($Url)
        $req.Timeout = $TimeoutSec * 1000
        $res = $req.GetResponse()
        $status = [int]$res.StatusCode
        $res.Close()
        return ($status -eq 200)
    } catch {
        return $false
    }
}

function Wait-For-Port {
    param([string]$Url, [int]$MaxAttempts = 30)
    $attempts = 0
    while ($attempts -lt $MaxAttempts) {
        if (Test-HttpEndpoint -Url $Url) {
            return $true
        }
        Start-Sleep -Milliseconds 500
        $attempts++
    }
    return $false
}

function Stop-ProofRailServices {
    Write-Banner "Stopping ProofRail Microservices" "Yellow"
    $ports = @(8000, 4000)
    $stoppedCount = 0

    foreach ($port in $ports) {
        try {
            $conns = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
            if ($conns) {
                $pids = $conns | Select-Object -ExpandProperty OwningProcess -Unique
                foreach ($procId in $pids) {
                    if ($procId -gt 0 -and $procId -ne $PID) {
                        $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
                        if ($p) {
                            Write-Step "⏹" "Stopping process $($p.ProcessName) (PID: $procId) on port :$port" "Yellow"
                            Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
                            $stoppedCount++
                        }
                    }
                }
            }
        } catch {
            # Ignore lookup errors
        }
    }

    if ($stoppedCount -eq 0) {
        Write-Step "ℹ" "No running services detected on ports :8000 or :4000." "DarkGray"
    } else {
        Write-Step "✔" "All ProofRail background services stopped cleanly." "Green"
    }
}

function Get-ProofRailStatus {
    Write-Banner "ProofRail Service Status & Health" "Cyan"
    
    # Forensics Worker :8000
    $fUp = Test-HttpEndpoint "http://127.0.0.1:8000/health"
    if ($fUp) {
        Write-Step "✔" "Python Forensics Worker : ONLINE  (http://127.0.0.1:8000/health)" "Green"
    } else {
        Write-Step "✘" "Python Forensics Worker : OFFLINE (port :8000)" "Red"
    }

    # Gateway :4000
    $gUp = Test-HttpEndpoint "http://127.0.0.1:4000/health"
    if ($gUp) {
        Write-Step "✔" "Rust Gateway Core       : ONLINE  (http://127.0.0.1:4000/health)" "Green"
    } else {
        Write-Step "✘" "Rust Gateway Core       : OFFLINE (port :4000)" "Red"
    }

    Write-Host ""
}

function Start-ProofRailServices {
    Write-Banner "Starting ProofRail Development Environment" "Cyan"

    # Check if Forensics is already running
    if (Test-HttpEndpoint "http://127.0.0.1:8000/health") {
        Write-Step "ℹ" "Python Forensics already active on http://127.0.0.1:8000" "DarkCyan"
    } else {
        Write-Step "🚀" "Launching Python Forensics Worker on port :8000..." "Cyan"
        $fArgs = @{
            FilePath = $PythonExe
            ArgumentList = @("-m", "uvicorn", "services.forensics.main:app", "--port", "8000", "--host", "127.0.0.1")
            WorkingDirectory = $RootDir
            WindowStyle = "Minimized"
            PassThru = $true
        }
        $fProc = Start-Process @fArgs
        
        Write-Step "⏳" "Waiting for Forensics health check..." "DarkGray"
        if (Wait-For-Port "http://127.0.0.1:8000/health" 25) {
            Write-Step "✔" "Python Forensics Worker online at http://127.0.0.1:8000 (PID: $($fProc.Id))" "Green"
        } else {
            Write-Step "✘" "Failed to start Python Forensics Worker." "Red"
            return
        }
    }

    # Check if Gateway is already running
    if (Test-HttpEndpoint "http://127.0.0.1:4000/health") {
        Write-Step "ℹ" "Rust Gateway already active on http://127.0.0.1:4000" "DarkCyan"
    } else {
        Write-Step "🚀" "Launching Rust Core Gateway on port :4000..." "Cyan"
        if (Test-Path $GatewayTarget) {
            $gArgs = @{
                FilePath = $GatewayTarget
                WorkingDirectory = $RootDir
                WindowStyle = "Minimized"
                PassThru = $true
            }
            $gProc = Start-Process @gArgs
        } else {
            $gArgs = @{
                FilePath = $CargoExe
                ArgumentList = @("run", "--manifest-path", "services/gateway/Cargo.toml")
                WorkingDirectory = $RootDir
                WindowStyle = "Minimized"
                PassThru = $true
            }
            $gProc = Start-Process @gArgs
        }

        Write-Step "⏳" "Waiting for Gateway health check..." "DarkGray"
        if (Wait-For-Port "http://127.0.0.1:4000/health" 30) {
            Write-Step "✔" "Rust Gateway Core online at http://127.0.0.1:4000 (PID: $($gProc.Id))" "Green"
        } else {
            Write-Step "✘" "Failed to start Rust Gateway Core." "Red"
            return
        }
    }

    # Display Ready Information
    Write-Banner "ProofRail System Ready" "Green"
    Write-Host "  • Forensics REST API : " -NoNewline; Write-Host "http://127.0.0.1:8000/docs" -ForegroundColor Cyan
    Write-Host "  • Gateway Core API   : " -NoNewline; Write-Host "http://127.0.0.1:4000/cases" -ForegroundColor Cyan
    Write-Host "  • WebSocket Live Hub : " -NoNewline; Write-Host "ws://127.0.0.1:4000/ws/feed" -ForegroundColor Cyan
    Write-Host "  • Trust Verification : " -NoNewline; Write-Host "http://127.0.0.1:4000/api/v1/trust/verify" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  Run '.\scripts\dev.ps1 -Action verify' to execute the full E2E verification." -ForegroundColor DarkGray
    Write-Host "  Run '.\scripts\dev.ps1 -Action stop' to terminate background services." -ForegroundColor DarkGray

    # Optional Flutter Dashboard launch
    if ($LaunchDashboard -or $Action -eq "dashboard") {
        Write-Banner "Launching Flutter Lender Dashboard" "Magenta"
        $DashboardDir = Join-Path $RootDir "apps\lender_dashboard"
        Start-Process -FilePath $FlutterExe -ArgumentList "run", "-d", "windows" -WorkingDirectory $DashboardDir
    }
}

function Run-AllUnitTests {
    Write-Banner "Executing Unit & Integration Tests Across All 4 Layers" "Cyan"

    # 1. Python Forensics
    Write-Host "`n[1/4] Python Forensics Tests (pytest)..." -ForegroundColor Yellow
    & $PythonExe -m pytest "$RootDir\services\forensics\tests"
    if ($LASTEXITCODE -ne 0) {
        Write-Step "✘" "Python forensics tests failed." "Red"
        exit 1
    }
    Write-Step "✔" "Python Forensics tests passed." "Green"

    # 2. Rust Gateway
    Write-Host "`n[2/4] Rust Gateway Tests (cargo test)..." -ForegroundColor Yellow
    & $CargoExe test --manifest-path "$RootDir\services\gateway\Cargo.toml"
    if ($LASTEXITCODE -ne 0) {
        Write-Step "✘" "Rust gateway tests failed." "Red"
        exit 1
    }
    Write-Step "✔" "Rust Gateway tests passed." "Green"

    # 3. Flutter Lender Dashboard
    Write-Host "`n[3/4] Flutter Lender Dashboard Tests (flutter test)..." -ForegroundColor Yellow
    Push-Location "$RootDir\apps\lender_dashboard"
    try {
        & $FlutterExe test
        if ($LASTEXITCODE -ne 0) {
            Write-Step "✘" "Flutter dashboard tests failed." "Red"
            exit 1
        }
        Write-Step "✔" "Flutter Lender Dashboard tests passed." "Green"
    } finally {
        Pop-Location
    }

    # 4. Kotlin Borrower Android App
    Write-Host "`n[4/4] Kotlin Android Borrower App Tests (gradlew test)..." -ForegroundColor Yellow
    Push-Location "$RootDir\apps\borrower_android"
    try {
        .\gradlew.bat test
        if ($LASTEXITCODE -ne 0) {
            Write-Step "✘" "Kotlin Android unit tests failed." "Red"
            exit 1
        }
        Write-Step "✔" "Kotlin Android tests passed." "Green"
    } finally {
        Pop-Location
    }

    Write-Banner "ALL 4 POLYGLOT LAYERS PASSED UNIT VERIFICATION" "Green"
}

function Run-E2EVerification {
    Write-Banner "Running Full ProofRail E2E Verification Suite" "Cyan"
    & $PythonExe "$RootDir\scripts\e2e_verify.py"
    if ($LASTEXITCODE -ne 0) {
        Write-Step "✘" "E2E Verification suite failed." "Red"
        exit 1
    }
}

# Dispatch Action
switch ($Action) {
    "start"     { Start-ProofRailServices }
    "stop"      { Stop-ProofRailServices }
    "status"    { Get-ProofRailStatus }
    "test"      { Run-AllUnitTests }
    "verify"    { Run-E2EVerification }
    "e2e"       { Run-E2EVerification }
    "dashboard" { Start-ProofRailServices }
    "help" {
        Get-Help $PSCommandPath
    }
}

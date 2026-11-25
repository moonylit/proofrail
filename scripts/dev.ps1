<#
.SYNOPSIS
    ProofRail Windows Multi-Process Development Runner and Orchestrator.

.DESCRIPTION
    Launches, stops, and verifies the ProofRail polyglot services:
    - Python Forensics Compute Worker (port :8000)
    - Rust Axum Core Gateway, Ed25519 Engine & Web Dashboard Host (port :4000)
    - Single-Port Web Dashboard & Mobile Borrower Portal
    - Kotlin Borrower Android App build & test suite

.EXAMPLE
    .\scripts\dev.ps1                      # Start all services & open Dashboard in browser
    .\scripts\dev.ps1 -RebuildWeb          # Rebuild React Web bundle and launch
    .\scripts\dev.ps1 -DevMode             # Run Vite React dev server with HMR on :5173
    .\scripts\dev.ps1 -Action stop         # Stop background services
    .\scripts\dev.ps1 -Action test         # Run unit & build checks across all 4 layers
    .\scripts\dev.ps1 -Action verify       # Run live E2E pipeline verification suite
    .\scripts\dev.ps1 -Action status       # Check service health and port statuses
#>

[CmdletBinding(DefaultParameterSetName = "Default")]
param(
    [Parameter(Position = 0)]
    [ValidateSet("start", "stop", "test", "verify", "e2e", "status", "dashboard", "help")]
    [string]$Action = "start",

    [switch]$Dashboard,
    [switch]$DevMode,
    [switch]$RebuildWeb,
    [switch]$NoBrowser,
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

$NpmExe = (Get-Command npm.cmd -ErrorAction SilentlyContinue).Source
if (-not $NpmExe) {
    $NpmExe = (Get-Command npm -ErrorAction SilentlyContinue).Source
}

# Resolve Gateway binary (pre-built or cargo run)
$GatewayTarget = Join-Path $RootDir "services\gateway\target\debug\proofrail-gateway.exe"
$WebIndexFile = Join-Path $RootDir "apps\web\dist\index.html"

# Handle switch flags mapped to actions
if ($Stop)     { $Action = "stop" }
if ($Test)     { $Action = "test" }
if ($Verify)   { $Action = "verify" }
if ($Status)   { $Action = "status" }
if ($Help)     { $Action = "help" }

function Write-Banner {
    param([string]$Text, [string]$Color = "Cyan")
    Write-Host ""
    Write-Host ("=" * 76) -ForegroundColor $Color
    Write-Host "  $Text" -ForegroundColor $Color
    Write-Host ("=" * 76) -ForegroundColor $Color
}

function Write-Step {
    param([string]$Tag, [string]$Text, [string]$Color = "White")
    Write-Host "  [$Tag] $Text" -ForegroundColor $Color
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
                            Write-Step "STOP" "Stopping process $($p.ProcessName) (PID: $procId) on port :$port" "Yellow"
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
        Write-Step "INFO" "No running services detected on ports :8000 or :4000." "DarkGray"
    } else {
        Write-Step "OK" "All ProofRail background services stopped cleanly." "Green"
    }
}

function Get-ProofRailStatus {
    Write-Banner "ProofRail Service Status and Health" "Cyan"
    
    # Forensics Worker :8000
    $fUp = Test-HttpEndpoint "http://127.0.0.1:8000/health"
    if ($fUp) {
        Write-Step "OK" "Python Forensics Worker : ONLINE  (http://127.0.0.1:8000/health)" "Green"
    } else {
        Write-Step "FAIL" "Python Forensics Worker : OFFLINE (port :8000)" "Red"
    }

    # Gateway :4000
    $gUp = Test-HttpEndpoint "http://127.0.0.1:4000/health"
    if ($gUp) {
        $lanUrl = "http://127.0.0.1:4000"
        try {
            $hRes = Invoke-RestMethod -Uri "http://127.0.0.1:4000/health" -TimeoutSec 2
            if ($hRes.lan_url) { $lanUrl = $hRes.lan_url }
        } catch {}
        Write-Step "OK" "Rust Gateway Core       : ONLINE  (LAN URL: $lanUrl)" "Green"
    } else {
        Write-Step "FAIL" "Rust Gateway Core       : OFFLINE (port :4000)" "Red"
    }

    Write-Host ""
}

function Build-WebFrontend {
    Write-Banner "Building React + Vite Web Console & Borrower Portal" "Cyan"
    Push-Location (Join-Path $RootDir "apps\web")
    try {
        if (-not (Test-Path "node_modules")) {
            Write-Step "INFO" "Installing npm dependencies..." "Cyan"
            & $NpmExe install
            if ($LASTEXITCODE -ne 0) {
                Write-Step "FAIL" "npm install failed." "Red"
                exit 1
            }
        }
        Write-Step "INFO" "Executing: npm run build" "Cyan"
        & $NpmExe run build
        if ($LASTEXITCODE -ne 0) {
            Write-Step "FAIL" "React web build failed." "Red"
            exit 1
        }
        Write-Step "OK" "React web bundle built cleanly (apps/web/dist)." "Green"
    } finally {
        Pop-Location
    }
}

function Start-ProofRailServices {
    Write-Banner "Starting ProofRail Development Environment" "Cyan"

    # Step 1: Ensure React Web bundle is built for single-port serving
    if ($RebuildWeb -or (-not (Test-Path $WebIndexFile))) {
        Build-WebFrontend
    }

    # Step 2: Check or start Python Forensics Worker
    if (Test-HttpEndpoint "http://127.0.0.1:8000/health") {
        Write-Step "INFO" "Python Forensics already active on http://127.0.0.1:8000" "DarkCyan"
    } else {
        Write-Step "START" "Launching Python Forensics Worker on port :8000..." "Cyan"
        $fArgs = @{
            FilePath = $PythonExe
            ArgumentList = @("-m", "uvicorn", "main:app", "--port", "8000", "--host", "127.0.0.1")
            WorkingDirectory = (Join-Path $RootDir "services\forensics")
            WindowStyle = "Minimized"
            PassThru = $true
        }
        $fProc = Start-Process @fArgs
        
        Write-Step "WAIT" "Waiting for Forensics health check..." "DarkGray"
        if (Wait-For-Port "http://127.0.0.1:8000/health" 25) {
            Write-Step "OK" "Python Forensics Worker online at http://127.0.0.1:8000 (PID: $($fProc.Id))" "Green"
        } else {
            Write-Step "FAIL" "Failed to start Python Forensics Worker." "Red"
            return
        }
    }

    # Step 3: Check or start Rust Core Gateway
    if (Test-HttpEndpoint "http://127.0.0.1:4000/health") {
        Write-Step "INFO" "Rust Gateway already active on http://127.0.0.1:4000" "DarkCyan"
    } else {
        Write-Step "START" "Launching Rust Core Gateway on port :4000..." "Cyan"
        if (Test-Path $GatewayTarget) {
            $gArgs = @{
                FilePath = $GatewayTarget
                WorkingDirectory = (Join-Path $RootDir "services\gateway")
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

        Write-Step "WAIT" "Waiting for Gateway health check..." "DarkGray"
        if (Wait-For-Port "http://127.0.0.1:4000/health" 30) {
            Write-Step "OK" "Rust Gateway Core online at http://127.0.0.1:4000 (PID: $($gProc.Id))" "Green"
        } else {
            Write-Step "FAIL" "Failed to start Rust Gateway Core." "Red"
            return
        }
    }

    # Query Gateway Health for LAN IP & URLs
    $lanUrl = "http://127.0.0.1:4000"
    $lanIp = "127.0.0.1"
    try {
        $hRes = Invoke-RestMethod -Uri "http://127.0.0.1:4000/health" -TimeoutSec 3
        if ($hRes.lan_url) { $lanUrl = $hRes.lan_url }
        if ($hRes.lan_ip)  { $lanIp  = $hRes.lan_ip }
    } catch {}

    # Step 4: Display Ready Information & URLs
    Write-Banner "ProofRail System Ready (Single-Port Gateway :4000)" "Green"
    Write-Host "  * Host LAN IP              : " -NoNewline; Write-Host $lanIp -ForegroundColor Yellow
    Write-Host "  * Lender Web Dashboard     : " -NoNewline; Write-Host "http://127.0.0.1:4000" -ForegroundColor Cyan
    Write-Host "  * LAN Lender Dashboard     : " -NoNewline; Write-Host $lanUrl -ForegroundColor Cyan
    Write-Host "  * Borrower Portal (Entry)  : " -NoNewline; Write-Host "$lanUrl/borrower" -ForegroundColor Cyan
    Write-Host "  * Mobile Borrower Portal   : " -NoNewline; Write-Host "$lanUrl/verify/<case_id>" -ForegroundColor Cyan
    Write-Host "  * Download Borrower APK    : " -NoNewline; Write-Host "$lanUrl/download/borrower.apk" -ForegroundColor Cyan
    Write-Host "  * Forensics Worker API     : " -NoNewline; Write-Host "http://127.0.0.1:8000/docs" -ForegroundColor DarkGray
    Write-Host "  * WebSocket Live Hub       : " -NoNewline; Write-Host "ws://127.0.0.1:4000/ws/feed" -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  Run '.\scripts\dev.ps1 -Action verify' to execute the full E2E verification." -ForegroundColor DarkGray
    Write-Host "  Run '.\scripts\dev.ps1 -Action stop' to terminate background services." -ForegroundColor DarkGray
    Write-Host ""

    # Open in browser unless -NoBrowser was specified
    if (-not $NoBrowser -and -not $ServicesOnly) {
        Write-Step "INFO" "Opening Lender Dashboard in default browser: http://127.0.0.1:4000" "Cyan"
        Start-Process "http://127.0.0.1:4000"
    }

    # Optional Vite DevMode launch
    if ($DevMode) {
        Write-Banner "Launching Vite React Dev Server on :5173" "Magenta"
        $WebDir = Join-Path $RootDir "apps\web"
        Start-Process -FilePath $NpmExe -ArgumentList "run", "dev" -WorkingDirectory $WebDir
    }
}

function Run-AllUnitTests {
    Write-Banner "Executing Unit & Integration Tests Across All 4 Layers" "Cyan"

    # 1. Python Forensics
    Write-Host "`n[1/4] Python Forensics Tests (pytest)..." -ForegroundColor Yellow
    & $PythonExe -m pytest "$RootDir\services\forensics\tests"
    if ($LASTEXITCODE -ne 0) {
        Write-Step "FAIL" "Python forensics tests failed." "Red"
        exit 1
    }
    Write-Step "OK" "Python Forensics tests passed." "Green"

    # 2. Rust Gateway
    Write-Host "`n[2/4] Rust Gateway Tests (cargo test)..." -ForegroundColor Yellow
    & $CargoExe test --manifest-path "$RootDir\services\gateway\Cargo.toml"
    if ($LASTEXITCODE -ne 0) {
        Write-Step "FAIL" "Rust gateway tests failed." "Red"
        exit 1
    }
    Write-Step "OK" "Rust Gateway tests passed." "Green"

    # 3. React Web Frontend
    Write-Host "`n[3/4] React Web Frontend Check (lint + build)..." -ForegroundColor Yellow
    Push-Location "$RootDir\apps\web"
    try {
        & $NpmExe run lint
        if ($LASTEXITCODE -ne 0) {
            Write-Step "FAIL" "Web frontend lint failed." "Red"
            exit 1
        }
        & $NpmExe run build
        if ($LASTEXITCODE -ne 0) {
            Write-Step "FAIL" "Web frontend build failed." "Red"
            exit 1
        }
        Write-Step "OK" "React Web Frontend check passed." "Green"
    } finally {
        Pop-Location
    }

    # 4. Kotlin Borrower Android App
    Write-Host "`n[4/4] Kotlin Android Borrower App Tests (gradlew test)..." -ForegroundColor Yellow
    Push-Location "$RootDir\apps\borrower_android"
    try {
        .\gradlew.bat testDebugUnitTest --console=plain
        if ($LASTEXITCODE -ne 0) {
            Write-Step "FAIL" "Kotlin Android unit tests failed." "Red"
            exit 1
        }
        Write-Step "OK" "Kotlin Android tests passed." "Green"
    } finally {
        Pop-Location
    }

    Write-Banner "ALL 4 POLYGLOT LAYERS PASSED UNIT VERIFICATION" "Green"
}

function Run-E2EVerification {
    Write-Banner "Running Full ProofRail E2E Verification Suite" "Cyan"
    & $PythonExe "$RootDir\scripts\e2e_verify.py"
    if ($LASTEXITCODE -ne 0) {
        Write-Step "FAIL" "E2E Verification suite failed." "Red"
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

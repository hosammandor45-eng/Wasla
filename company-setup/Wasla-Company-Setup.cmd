<# : batch part
@echo off
rem ============================================================
rem  Wasla (وصله) - Company PC setup
rem  Installs Wasla as a Windows service (starts with Windows),
rem  sets a permanent password you type, and shows the PC's ID.
rem  The password is NOT stored in this file.
rem ============================================================
set "WASLA_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([IO.File]::ReadAllText($env:WASLA_SELF))"
exit /b
#>

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
$Host.UI.RawUI.WindowTitle = 'Wasla - Company Setup'
$self = $env:WASLA_SELF

function Pause-Exit([int]$code) {
    Write-Host ''
    Read-Host 'Press Enter to close' | Out-Null
    exit $code
}

# --- 1. Run as Administrator -------------------------------------------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Asking for Administrator permission...'
    Start-Process -FilePath 'cmd.exe' -ArgumentList "/c `"`"$self`"`"" -Verb RunAs
    exit 0
}

Write-Host ''
Write-Host '  ==============================================' -ForegroundColor Green
Write-Host '     Wasla - Company PC Setup (unattended access)' -ForegroundColor Green
Write-Host '  ==============================================' -ForegroundColor Green
Write-Host ''

$dir = Split-Path -Parent $self
$app = Join-Path $env:ProgramFiles 'Wasla\Wasla.exe'

# Runs Wasla with arguments and returns what it prints.
function Invoke-Wasla([string[]]$argList) {
    $out = [IO.Path]::GetTempFileName()
    try {
        $p = Start-Process -FilePath $app -ArgumentList $argList -Wait -PassThru -WindowStyle Hidden -RedirectStandardOutput $out
        return ((Get-Content -LiteralPath $out -Raw -ErrorAction SilentlyContinue) + '').Trim()
    } finally {
        Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
    }
}

# --- 2. Install (if not installed yet) ---------------------------------------
if (Test-Path -LiteralPath $app) {
    Write-Host '[1/4] Wasla is already installed.' -ForegroundColor Cyan
} else {
    $src = Get-ChildItem -LiteralPath $dir -Filter 'wasla-*.exe' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime | Select-Object -Last 1
    if (-not $src) {
        Write-Host '[1/4] Downloading the latest Wasla from GitHub...' -ForegroundColor Cyan
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $url = 'https://github.com/hosammandor45-eng/Wasla/releases/download/latest/wasla-1.5.5-x86_64.exe'
        $dest = Join-Path $env:TEMP 'wasla-setup-x86_64.exe'
        try {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing
        } catch {
            Write-Host "Download failed: $($_.Exception.Message)" -ForegroundColor Red
            Write-Host 'Put wasla-x.x.x-x86_64.exe next to this file and run it again.'
            Pause-Exit 1
        }
        $src = Get-Item -LiteralPath $dest
    }
    Write-Host "[1/4] Installing Wasla from $($src.Name) ..." -ForegroundColor Cyan
    Start-Process -FilePath $src.FullName -ArgumentList '--silent-install' -Wait
    $waited = 0
    while (-not (Test-Path -LiteralPath $app) -and $waited -lt 180) { Start-Sleep -Seconds 2; $waited += 2 }
    if (-not (Test-Path -LiteralPath $app)) {
        Write-Host 'Installation did not finish. Run this file again.' -ForegroundColor Red
        Pause-Exit 1
    }
    Write-Host '      Installed. Waiting for the Wasla service to start...'
    Start-Sleep -Seconds 10
}

# --- 3. Make sure the service starts with Windows ----------------------------
Write-Host '[2/4] Setting Wasla to start automatically with Windows...' -ForegroundColor Cyan
$svc = Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'Wasla*' -or $_.DisplayName -like 'Wasla*' } | Select-Object -First 1
if ($svc) {
    Set-Service -Name $svc.Name -StartupType Automatic
    if ($svc.Status -ne 'Running') { Start-Service -Name $svc.Name; Start-Sleep -Seconds 5 }
    Write-Host "      Service '$($svc.Name)' is running and set to Automatic."
} else {
    Write-Host '      Could not find the Wasla service. Open Wasla > Settings and enable "Start service".' -ForegroundColor Yellow
}

# --- 4. Permanent password ---------------------------------------------------
Write-Host '[3/4] Choose the permanent password for this PC.' -ForegroundColor Cyan
Write-Host '      Use 8+ characters. You will type it on your phone to connect.'
function Read-Plain([string]$prompt) {
    $sec = Read-Host $prompt -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
while ($true) {
    $p1 = Read-Plain '      Password'
    if ($p1.Length -lt 8) { Write-Host '      Too short, use at least 8 characters.' -ForegroundColor Yellow; continue }
    if ($p1 -match '\s|"') { Write-Host '      Do not use spaces or double quotes.' -ForegroundColor Yellow; continue }
    $p2 = Read-Plain '      Repeat password'
    if ($p1 -ne $p2) { Write-Host '      Passwords do not match, try again.' -ForegroundColor Yellow; continue }
    break
}
$ok = $false
for ($i = 0; $i -lt 6 -and -not $ok; $i++) {
    $res = Invoke-Wasla @('--password', $p1)
    if ($res -match 'Done') { $ok = $true } else { Start-Sleep -Seconds 5 }
}
$p1 = $null; $p2 = $null
if ($ok) {
    Write-Host '      Permanent password saved.' -ForegroundColor Green
} else {
    Write-Host "      Could not set the password automatically ($res)." -ForegroundColor Yellow
    Write-Host '      Open Wasla > Settings > Security > Set permanent password.'
}

# Accept the permanent password (and the one-time password) for incoming connections.
Invoke-Wasla @('--option', 'verification-method', 'use-both-passwords') | Out-Null
Invoke-Wasla @('--option', 'approve-mode', 'password') | Out-Null

# --- 5. Keep the PC awake when on power --------------------------------------
$ans = Read-Host '      Stop this PC from sleeping when plugged in? (Y/N)'
if ($ans -match '^[Yy]') {
    powercfg /change standby-timeout-ac 0 | Out-Null
    powercfg /change hibernate-timeout-ac 0 | Out-Null
    Write-Host '      Sleep disabled on AC power.'
}

# --- 6. Show the ID ----------------------------------------------------------
Write-Host '[4/4] Reading this PC''s Wasla ID...' -ForegroundColor Cyan
$id = ''
for ($i = 0; $i -lt 6 -and -not $id; $i++) {
    $id = (Invoke-Wasla @('--get-id')) -replace '\s', ''
    if (-not $id) { Start-Sleep -Seconds 5 }
}
Write-Host ''
Write-Host '  ==============================================' -ForegroundColor Green
if ($id) {
    Write-Host "     PC name : $env:COMPUTERNAME" -ForegroundColor White
    Write-Host "     Wasla ID: $id" -ForegroundColor White
    $note = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Wasla-ID.txt'
    "PC: $env:COMPUTERNAME`r`nWasla ID: $id`r`n(The password is not saved here.)" | Set-Content -LiteralPath $note -Encoding UTF8
    Write-Host "     Saved to the Desktop: Wasla-ID.txt" -ForegroundColor Gray
} else {
    Write-Host '     Open Wasla on this PC to see its ID.' -ForegroundColor Yellow
}
Write-Host '  ==============================================' -ForegroundColor Green
Write-Host '  Done. On your phone: open Wasla, type the ID, then the password.'
Pause-Exit 0

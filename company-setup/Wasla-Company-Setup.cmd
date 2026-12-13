<# : batch part
@echo off
rem ============================================================
rem  Wasla - Company PC setup (unattended access)
rem  - Installs Wasla as a Windows service that starts with Windows
rem    and restarts itself if it stops.
rem  - Sets a permanent password that you type (never stored here).
rem  - Checks that every step really worked, then shows the PC's ID.
rem  Log: C:\ProgramData\Wasla\setup-log.txt
rem
rem  Optional, for automated rollout (Administrator, no prompts):
rem    set WASLA_PASSWORD=YourPassword
rem    set WASLA_NONINTERACTIVE=1
rem    set WASLA_NO_SLEEP=1      (also disable sleep on AC power)
rem ============================================================
set "WASLA_SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([IO.File]::ReadAllText($env:WASLA_SELF))"
exit /b %ERRORLEVEL%
#>

$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try { $Host.UI.RawUI.WindowTitle = 'Wasla - Company Setup' } catch {}

$self        = $env:WASLA_SELF
$interactive = ($env:WASLA_NONINTERACTIVE -ne '1')
$repo        = 'hosammandor45-eng/Wasla'
$appName     = 'Wasla'
$app         = Join-Path $env:ProgramFiles "$appName\$appName.exe"
$svcConfig   = Join-Path $env:SystemRoot "ServiceProfiles\LocalService\AppData\Roaming\$appName\config\$appName.toml"
$logDir      = Join-Path $env:ProgramData $appName
$logFile     = Join-Path $logDir 'setup-log.txt'
$script:problems = New-Object System.Collections.Generic.List[string]

function Finish([int]$code) {
    try { Stop-Transcript | Out-Null } catch {}
    if ($interactive) {
        Write-Host ''
        Read-Host 'Press Enter to close' | Out-Null
    }
    exit $code
}
function Step([string]$text) { Write-Host ''; Write-Host $text -ForegroundColor Cyan }
function Good([string]$text) { Write-Host "      OK   $text" -ForegroundColor Green }
function Warn([string]$text) { Write-Host "      WARN $text" -ForegroundColor Yellow; $script:problems.Add($text) }
function Fail([string]$text) { Write-Host "      FAIL $text" -ForegroundColor Red; Write-Host "      Log: $logFile"; Finish 1 }

# --- Administrator ------------------------------------------------------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    if (-not $interactive) { Write-Host 'Run this as Administrator.'; exit 1 }
    Write-Host 'Asking for Administrator permission...'
    Start-Process -FilePath 'cmd.exe' -ArgumentList "/c `"`"$self`"`"" -Verb RunAs
    exit 0
}

New-Item -ItemType Directory -Force -Path $logDir | Out-Null
try { Start-Transcript -Path $logFile -Append | Out-Null } catch {}

Write-Host ''
Write-Host '  ================================================' -ForegroundColor Green
Write-Host '     Wasla - Company PC Setup (unattended access)' -ForegroundColor Green
Write-Host '  ================================================' -ForegroundColor Green
Write-Host "  PC: $env:COMPUTERNAME   $(Get-Date -Format 'yyyy-MM-dd HH:mm')"

# Runs Wasla with arguments and returns what it prints (it is a GUI program,
# so its output is only visible when redirected).
function Invoke-Wasla([string[]]$argList) {
    $out = [IO.Path]::GetTempFileName()
    try {
        # Wait for this process only: -Wait would also wait for anything it starts.
        $p = Start-Process -FilePath $app -ArgumentList $argList -PassThru -WindowStyle Hidden -RedirectStandardOutput $out
        if (-not $p.WaitForExit(60000)) { try { $p.Kill() } catch {} }
        return ((Get-Content -LiteralPath $out -Raw -ErrorAction SilentlyContinue) + '').Trim()
    } finally {
        Remove-Item -LiteralPath $out -Force -ErrorAction SilentlyContinue
    }
}
function Get-WaslaService {
    Get-Service -Name $appName -ErrorAction SilentlyContinue
}
function Get-StoredPasswordField {
    if (-not (Test-Path -LiteralPath $svcConfig)) { return $null }
    $line = Select-String -LiteralPath $svcConfig -Pattern "^\s*password\s*=\s*'(.*)'\s*$" | Select-Object -First 1
    if ($line) { return $line.Matches[0].Groups[1].Value } else { return '' }
}

# --- 1. Install ---------------------------------------------------------------
Step '[1/5] Installing Wasla'
if (Test-Path -LiteralPath $app) {
    Good "Already installed: $app"
} else {
    $dir = Split-Path -Parent $self
    $src = Get-ChildItem -LiteralPath $dir -Filter 'wasla-*-x86_64.exe' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime | Select-Object -Last 1
    if ($src) {
        Good "Using the installer next to this file: $($src.Name)"
    } else {
        Write-Host '      Downloading the latest Wasla from GitHub...'
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        $asset = $null
        try {
            $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/tags/latest" -UseBasicParsing -Headers @{ 'User-Agent' = 'wasla-setup' }
            $asset = $rel.assets | Where-Object { $_.name -like 'wasla-*-x86_64.exe' } | Select-Object -First 1
        } catch {
            Warn "Could not read the release list ($($_.Exception.Message)); using the default link."
        }
        if ($asset) { $url = $asset.browser_download_url; $name = $asset.name }
        else { $name = 'wasla-1.5.5-x86_64.exe'; $url = "https://github.com/$repo/releases/download/latest/$name" }
        $dest = Join-Path $env:TEMP $name
        try { Invoke-WebRequest -Uri $url -OutFile $dest -UseBasicParsing }
        catch { Fail "Download failed: $($_.Exception.Message). Put the wasla-x.x.x-x86_64.exe file next to this file and run it again." }
        if ($asset -and $asset.digest -and $asset.digest -like 'sha256:*') {
            $expected = $asset.digest.Substring(7).ToLower()
            $actual = (Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash.ToLower()
            if ($expected -ne $actual) {
                Remove-Item -LiteralPath $dest -Force -ErrorAction SilentlyContinue
                Fail 'The downloaded file is damaged or was changed (SHA-256 does not match GitHub). Nothing was installed.'
            }
            Good 'Download verified (SHA-256 matches GitHub).'
        } else {
            Warn 'GitHub did not give a checksum, so the download could not be verified.'
        }
        $src = Get-Item -LiteralPath $dest
    }
    Write-Host '      Installing (this takes up to a minute)...'
    $p = Start-Process -FilePath $src.FullName -ArgumentList '--silent-install' -PassThru
    [void]$p.WaitForExit(180000)
    $waited = 0
    while (-not (Test-Path -LiteralPath $app) -and $waited -lt 180) { Start-Sleep -Seconds 2; $waited += 2 }
    if (-not (Test-Path -LiteralPath $app)) { Fail 'Installation did not finish. Run this file again.' }
    Good "Installed: $app"
}

# --- 2. Service: start with Windows, restart if it stops ---------------------
Step '[2/5] Making Wasla start with Windows'
$svc = $null
for ($i = 0; $i -lt 30 -and -not $svc; $i++) { $svc = Get-WaslaService; if (-not $svc) { Start-Sleep -Seconds 2 } }
if (-not $svc) {
    Write-Host '      Service missing, asking Wasla to install it...'
    Invoke-Wasla @('--install-service') | Out-Null
    Start-Sleep -Seconds 5
    $svc = Get-WaslaService
}
if (-not $svc) { Fail "The '$appName' service was not created." }
Set-Service -Name $appName -StartupType Automatic
& sc.exe failure $appName reset= 86400 actions= restart/5000/restart/10000/restart/60000 | Out-Null
if ((Get-WaslaService).Status -ne 'Running') { Start-Service -Name $appName }
for ($i = 0; $i -lt 15 -and (Get-WaslaService).Status -ne 'Running'; $i++) { Start-Sleep -Seconds 2 }
$svc = Get-WaslaService
$startType = (Get-CimInstance Win32_Service -Filter "Name='$appName'").StartMode
$recovery = (& sc.exe qfailure $appName) -join ' '
if ($svc.Status -eq 'Running') { Good 'Service is running.' } else { Fail "Service is not running (status: $($svc.Status))." }
if ($startType -eq 'Auto') { Good 'Starts automatically with Windows.' } else { Warn "Startup type is '$startType', expected Auto." }
if ($recovery -match 'RESTART') { Good 'Restarts by itself if it ever stops.' } else { Warn 'Could not set automatic restart on failure.' }

# --- 3. Permanent password -----------------------------------------------------
Step '[3/5] Permanent password'
function Read-Plain([string]$prompt) {
    $sec = Read-Host $prompt -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
function Test-PasswordRules([string]$p) {
    if ($p.Length -lt 8) { return 'Use at least 8 characters.' }
    if ($p -match '\s|"') { return 'Do not use spaces or double quotes.' }
    return ''
}
if ($env:WASLA_PASSWORD) {
    $pw = $env:WASLA_PASSWORD
    $why = Test-PasswordRules $pw
    if ($why) { Fail "WASLA_PASSWORD: $why" }
} elseif (-not $interactive) {
    Fail 'WASLA_PASSWORD is not set.'
} else {
    Write-Host '      You will type this on your phone to connect. It is not shown or saved here.'
    while ($true) {
        $pw = Read-Plain '      Password (8+ characters)'
        $why = Test-PasswordRules $pw
        if ($why) { Write-Host "      $why" -ForegroundColor Yellow; continue }
        $p2 = Read-Plain '      Repeat password'
        if ($pw -ne $p2) { Write-Host '      Passwords do not match, try again.' -ForegroundColor Yellow; continue }
        $p2 = $null
        break
    }
}
$before = Get-StoredPasswordField
$res = ''
$ok = $false
for ($i = 0; $i -lt 8 -and -not $ok; $i++) {
    $res = Invoke-Wasla @('--password', $pw)
    if ($res -match 'Done') { $ok = $true } else { Start-Sleep -Seconds 5 }
}
$pw = $null
[Environment]::SetEnvironmentVariable('WASLA_PASSWORD', $null, 'Process')
if (-not $ok) {
    Fail "Wasla did not accept the password ($res). Open Wasla > Settings > Security > Set permanent password."
}
Start-Sleep -Seconds 2
$after = Get-StoredPasswordField
if ($null -eq $after) {
    Warn "Could not find the service settings file to double-check ($svcConfig)."
} elseif ($after -eq '') {
    Fail 'Wasla said Done, but no password is stored in its settings.'
} elseif ($after -eq $before) {
    Good 'Password stored (it was already the same).'
} else {
    Good 'Password stored in the service settings.'
}

# --- 4. Connection rules -------------------------------------------------------
Step '[4/5] Connection rules'
$wanted = [ordered]@{
    'verification-method' = 'use-both-passwords'   # permanent password works, one-time password still shown
    'approve-mode'        = 'password'             # nobody needs to click Accept on this PC
}
foreach ($k in $wanted.Keys) {
    Invoke-Wasla @('--option', $k, $wanted[$k]) | Out-Null
    $now = Invoke-Wasla @('--option', $k)
    if ($now -eq $wanted[$k]) { Good "$k = $now" } else { Warn "$k is '$now', expected '$($wanted[$k])'." }
}
$noSleep = $env:WASLA_NO_SLEEP -eq '1'
if (-not $noSleep -and $interactive) {
    $noSleep = (Read-Host '      Stop this PC from sleeping when plugged in? (Y/N)') -match '^[Yy]'
}
if ($noSleep) {
    powercfg /change standby-timeout-ac 0 | Out-Null
    powercfg /change hibernate-timeout-ac 0 | Out-Null
    Good 'Sleep disabled on AC power.'
}

# --- 5. ID ------------------------------------------------------------------------
Step '[5/5] This PC''s Wasla ID'
$id = ''
for ($i = 0; $i -lt 12 -and -not $id; $i++) {
    $id = ((Invoke-Wasla @('--get-id')) -replace '\s', '')
    if ($id -notmatch '^\d{6,12}$') { $id = ''; Start-Sleep -Seconds 5 }
}
Write-Host ''
Write-Host '  ================================================' -ForegroundColor Green
if ($id) {
    Write-Host "     PC name : $env:COMPUTERNAME" -ForegroundColor White
    Write-Host "     Wasla ID: $id" -ForegroundColor White
    try {
        $note = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Wasla-ID.txt'
        "PC: $env:COMPUTERNAME`r`nWasla ID: $id`r`n(The password is not saved here.)" | Set-Content -LiteralPath $note -Encoding UTF8
        Write-Host '     Saved to the Desktop: Wasla-ID.txt' -ForegroundColor Gray
    } catch {}
} else {
    Warn 'The ID is not ready yet (no internet?). Open Wasla on this PC to see it.'
}
Write-Host '  ================================================' -ForegroundColor Green
if ($script:problems.Count -gt 0) {
    Write-Host "  Finished with $($script:problems.Count) warning(s):" -ForegroundColor Yellow
    $script:problems | ForEach-Object { Write-Host "   - $_" -ForegroundColor Yellow }
    Write-Host "  Log: $logFile"
} else {
    Write-Host '  All checks passed. On your phone: open Wasla, type the ID, then the password.' -ForegroundColor Green
}
Finish 0

<#
.SYNOPSIS
    Stops and disables Dell services based on include/exclude lists from config.

.DESCRIPTION
    Reads service lists from config\dell-bloat-config.json and disables matching
    Dell services. Supports two modes:

    - Include mode: Only disables services listed in the include list.
    - Exclude mode: Disables ALL Dell services except those in the exclude list.

    The mode is set in the config file but can be overridden with -Mode.
    Requires interactive confirmation before making changes.

.PARAMETER Mode
    Override the mode from the config file. Valid values: Include, Exclude.

.PARAMETER ConfigPath
    Path to the JSON config file. Defaults to ..\config\dell-bloat-config.json.

.NOTES
    Author:         Nash Consulting
    Requires:       PowerShell 5.1+, Administrator privileges
    Compatibility:  Windows 10/11

.LINK
    https://github.com/nolannash/Remove-DellBloat
#>

#Requires -RunAsAdministrator

[CmdletBinding()]
param(
    [ValidateSet("Include", "Exclude")]
    [string]$Mode,

    [string]$ConfigPath = (Join-Path $PSScriptRoot "..\config\dell-bloat-config.json")
)

# --- Configuration ---
$LogDir  = Join-Path $PSScriptRoot "outputs"
$LogFile = Join-Path $LogDir "Disable-DellServices_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"

# --- Helper Functions ---

function Write-Log {
    param(
        [string]$Message,
        [ConsoleColor]$Color = 'White'
    )
    Write-Host $Message -ForegroundColor $Color
    Add-Content -Path $LogFile -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
}

function Test-ServiceMatchesList {
    param(
        [object]$Service,
        [string[]]$NameList
    )
    foreach ($name in $NameList) {
        $escaped = [regex]::Escape($name)
        if ($Service.Name -match $escaped -or $Service.DisplayName -match $escaped) {
            return $true
        }
    }
    return $false
}

# --- Initialize ---

if (-not (Test-Path $LogDir)) {
    New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
}
Set-Content -Path $LogFile -Value "Disable-DellServices - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

Write-Log ""
Write-Log "Disable-DellServices - Dell Service Management" -Color Green
Write-Log ("=" * 60) -Color Cyan
Write-Log "Computer: $env:COMPUTERNAME | User: $env:USERNAME"

# --- Load Config ---

if (-not (Test-Path $ConfigPath)) {
    Write-Log "[FAIL] Config not found: $ConfigPath" -Color Red
    exit 1
}

try {
    $config = (Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json).services

    if (-not $Mode) { $Mode = $config.mode }
    $Mode = $Mode.ToLower()

    if ($Mode -notin @("include", "exclude")) {
        Write-Log "[FAIL] Invalid mode '$Mode'. Use 'include' or 'exclude'." -Color Red
        exit 1
    }

    $includeNames = @($config.include | ForEach-Object { $_.name })
    $excludeNames = @($config.exclude | ForEach-Object { $_.name })

    Write-Log "Config loaded. Mode: $($Mode.ToUpper())" -Color Cyan
    Write-Log ""
}
catch {
    Write-Log "[FAIL] Config parse error: $($_.Exception.Message)" -Color Red
    exit 1
}

# --- Discover Dell Services ---

Write-Log "Scanning for Dell services..." -Color Cyan

$allDellServices = Get-Service -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match "Dell" -or $_.DisplayName -match "Dell" }

if (-not $allDellServices -or $allDellServices.Count -eq 0) {
    Write-Log "No Dell services found." -Color Yellow
    exit 0
}

Write-Log "Found $($allDellServices.Count) Dell service(s)." -Color Green

# --- Filter Based on Mode ---

$servicesToDisable = @()
$servicesProtected = @()

foreach ($svc in $allDellServices) {
    if ($Mode -eq "include") {
        if (Test-ServiceMatchesList -Service $svc -NameList $includeNames) {
            $servicesToDisable += $svc
        }
    }
    elseif ($Mode -eq "exclude") {
        if (Test-ServiceMatchesList -Service $svc -NameList $excludeNames) {
            $servicesProtected += $svc
        }
        else {
            $servicesToDisable += $svc
        }
    }
}

# Deduplicate
$servicesToDisable = $servicesToDisable | Sort-Object Name -Unique

# Show protected
if ($servicesProtected.Count -gt 0) {
    Write-Log ""
    Write-Log "Protected (will NOT be disabled):" -Color Green
    foreach ($svc in $servicesProtected) {
        Write-Log "  [KEEP] $($svc.DisplayName) [$($svc.Name)]" -Color Green
    }
}

if ($servicesToDisable.Count -eq 0) {
    Write-Log ""
    Write-Log "No Dell services match disable criteria." -Color Yellow
    exit 0
}

# Show services to disable
Write-Log ""
Write-Log "Targeted for disable ($($servicesToDisable.Count)):" -Color Yellow
foreach ($svc in $servicesToDisable) {
    $statusColor = if ($svc.Status -eq "Running") { 'Red' } else { 'DarkYellow' }
    Write-Log "  [DISABLE] $($svc.DisplayName) [$($svc.Name)] - $($svc.Status)" -Color $statusColor
}

# --- Confirm ---

Write-Log ""
$confirm = Read-Host "Type 'YES' to proceed"
if ($confirm -ne "YES") {
    Write-Log "Cancelled by user." -Color Yellow
    exit 0
}

# --- Execute ---

Write-Log ""
Write-Log "Processing services..." -Color Cyan
Write-Log ("-" * 60) -Color Gray

$successCount = 0
$failCount    = 0

foreach ($svc in $servicesToDisable) {
    Write-Log ""
    Write-Log "Processing: $($svc.DisplayName) [$($svc.Name)]" -Color Yellow

    try {
        # Stop if running
        if ($svc.Status -eq "Running") {
            Write-Log "  Stopping..." -Color White
            Stop-Service -Name $svc.Name -Force -ErrorAction Stop
        }

        # Disable
        Write-Log "  Disabling..." -Color White
        Set-Service -Name $svc.Name -StartupType Disabled -ErrorAction Stop

        Write-Log "  [OK] Stopped and disabled." -Color Green
        $successCount++
    }
    catch {
        Write-Log "  [FAIL] $($_.Exception.Message)" -Color Red
        $failCount++
    }
}

# --- Summary ---

Write-Log ""
Write-Log ("=" * 60) -Color Cyan
Write-Log "  Disabled: $successCount | Failed: $failCount"

if ($successCount -gt 0) {
    Write-Log "  Services will not start on next boot." -Color Green
    Write-Log "  A reboot is recommended." -Color Yellow
}

Write-Log "  Log: $LogFile" -Color Cyan
Write-Log ""
<#
.SYNOPSIS
    Removes Dell applications based on include/exclude lists from config.

.DESCRIPTION
    Reads application lists from config\dell-bloat-config.json and removes matching
    Dell software from the system. Supports two modes:

    - Include mode: Only removes apps listed in the include list.
    - Exclude mode: Removes ALL Dell apps except those in the exclude list.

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
$LogFile = Join-Path $LogDir "Remove-DellApps_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"

# --- Helper Functions ---

function Write-Log {
    param(
        [string]$Message,
        [ConsoleColor]$Color = 'White'
    )
    Write-Host $Message -ForegroundColor $Color
    Add-Content -Path $LogFile -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
}

function Get-DellAppsFromRegistry {
    <#
    .SYNOPSIS
        Scans 32-bit and 64-bit uninstall registry keys for Dell applications.
        Does NOT use Win32_Product (slow, triggers MSI consistency checks).
    #>
    $apps = @()
    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    foreach ($path in $regPaths) {
        $found = Get-ItemProperty $path -ErrorAction SilentlyContinue |
            Where-Object {
                $_.DisplayName -match "Dell" -and
                -not [string]::IsNullOrWhiteSpace($_.UninstallString)
            } |
            Select-Object DisplayName, UninstallString,
                @{N = "InstallLocation"; E = { $_.InstallLocation } }

        if ($found) { $apps += $found }
    }

    return ($apps | Sort-Object DisplayName -Unique)
}

function Test-AppMatchesList {
    <#
    .SYNOPSIS
        Checks if an app's DisplayName matches any entry in a name list.
    #>
    param(
        [string]$DisplayName,
        [string[]]$NameList
    )
    foreach ($name in $NameList) {
        if ($DisplayName -match [regex]::Escape($name)) {
            return $true
        }
    }
    return $false
}

function Invoke-Uninstall {
    <#
    .SYNOPSIS
        Executes an uninstall string, handling MSI and EXE installers.
    #>
    param([string]$UninstallString)

    if ($UninstallString -match "msiexec") {
        # Extract GUID and run silent MSI uninstall
        $guid = $UninstallString -replace ".*(\{[0-9A-Fa-f-]+\}).*", '$1'
        if ($guid -match "^\{") {
            Start-Process -FilePath "msiexec.exe" -ArgumentList "/x $guid /qn /norestart" -Wait -NoNewWindow
        }
        else {
            throw "Could not extract GUID from MSI uninstall string: $UninstallString"
        }
    }
    elseif ($UninstallString -match '^"(.+?)"(.*)$') {
        # Quoted exe path with optional arguments
        $exePath = $matches[1]
        $args    = ($matches[2].Trim() + " /quiet /norestart").Trim()
        Start-Process -FilePath $exePath -ArgumentList $args -Wait -NoNewWindow
    }
    else {
        # Unquoted or non-standard — wrap in cmd
        Start-Process -FilePath "cmd.exe" -ArgumentList "/c `"$UninstallString /quiet /norestart`"" -Wait -NoNewWindow
    }
}

# --- Initialize ---

if (-not (Test-Path $LogDir)) {
    New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
}
Set-Content -Path $LogFile -Value "Remove-DellApps - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

Write-Log ""
Write-Log "Remove-DellApps - Dell Application Removal" -Color Green
Write-Log ("=" * 60) -Color Cyan
Write-Log "Computer: $env:COMPUTERNAME | User: $env:USERNAME"

# --- Load Config ---

if (-not (Test-Path $ConfigPath)) {
    Write-Log "[FAIL] Config not found: $ConfigPath" -Color Red
    exit 1
}

try {
    $config = (Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json).apps

    # Determine mode: parameter override > config file
    if (-not $Mode) { $Mode = $config.mode }
    $Mode = $Mode.ToLower()

    if ($Mode -notin @("include", "exclude")) {
        Write-Log "[FAIL] Invalid mode '$Mode'. Use 'include' or 'exclude'." -Color Red
        exit 1
    }

    # Extract name lists from config objects
    $includeNames = @($config.include | ForEach-Object { $_.name })
    $excludeNames = @($config.exclude | ForEach-Object { $_.name })

    Write-Log "Config loaded. Mode: $($Mode.ToUpper())" -Color Cyan
    Write-Log ""
}
catch {
    Write-Log "[FAIL] Config parse error: $($_.Exception.Message)" -Color Red
    exit 1
}

# --- Discover Dell Apps ---

Write-Log "Scanning for Dell applications..." -Color Cyan
$allDellApps = Get-DellAppsFromRegistry

if ($allDellApps.Count -eq 0) {
    Write-Log "No Dell applications found." -Color Yellow
    exit 0
}

Write-Log "Found $($allDellApps.Count) Dell application(s) in registry." -Color Green

# --- Filter Based on Mode ---

$appsToRemove = @()
$appsProtected = @()

foreach ($app in $allDellApps) {
    if ($Mode -eq "include") {
        if (Test-AppMatchesList -DisplayName $app.DisplayName -NameList $includeNames) {
            $appsToRemove += $app
        }
    }
    elseif ($Mode -eq "exclude") {
        if (Test-AppMatchesList -DisplayName $app.DisplayName -NameList $excludeNames) {
            $appsProtected += $app
        }
        else {
            $appsToRemove += $app
        }
    }
}

# Show protected apps
if ($appsProtected.Count -gt 0) {
    Write-Log ""
    Write-Log "Protected (will NOT be removed):" -Color Green
    foreach ($app in $appsProtected) {
        Write-Log "  [KEEP] $($app.DisplayName)" -Color Green
    }
}

# Check if anything to remove
if ($appsToRemove.Count -eq 0) {
    Write-Log ""
    Write-Log "No Dell applications match removal criteria." -Color Yellow
    exit 0
}

# Show apps to remove
Write-Log ""
Write-Log "Targeted for removal ($($appsToRemove.Count)):" -Color Yellow
foreach ($app in $appsToRemove) {
    Write-Log "  [REMOVE] $($app.DisplayName)" -Color Red
}

# --- Confirm ---

Write-Log ""
$confirm = Read-Host "Type 'YES' to proceed with uninstallation"
if ($confirm -ne "YES") {
    Write-Log "Cancelled by user." -Color Yellow
    exit 0
}

# --- Execute Removal ---

Write-Log ""
Write-Log "Beginning removal..." -Color Cyan
Write-Log ("-" * 60) -Color Gray

$successCount = 0
$failCount    = 0

foreach ($app in $appsToRemove) {
    Write-Log ""
    Write-Log "Uninstalling: $($app.DisplayName)" -Color Yellow

    try {
        Invoke-Uninstall -UninstallString $app.UninstallString
        Write-Log "  [OK] Uninstalled." -Color Green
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
Write-Log "  Removed: $successCount | Failed: $failCount"

if ($successCount -gt 0) {
    Write-Log "  A reboot may be required for full effect." -Color Yellow
}

Write-Log "  Log: $LogFile" -Color Cyan
Write-Log ""
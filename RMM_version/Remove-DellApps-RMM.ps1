<#
.SYNOPSIS
    Removes Dell applications. RMM-optimized, no confirmation prompt.

.DESCRIPTION
    Reads config, discovers Dell apps, and removes them without interactive confirmation.

    Exit Codes:
        0 = All targeted apps removed successfully
        1 = Script or config error
        2 = No Dell apps found matching criteria
        3 = Partial success (some removals failed)

.PARAMETER Mode
    Override the mode from config. Valid values: Include, Exclude.

.PARAMETER ConfigPath
    Path to JSON config. Defaults to ..\config\dell-bloat-config.json.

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

$LogDir  = Join-Path $PSScriptRoot "outputs"
$LogFile = Join-Path $LogDir "Remove-DellApps_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
$ExitCode = 0

function Write-Log {
    param([string]$Message)
    $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
    Write-Output $line
    Add-Content -Path $LogFile -Value $line
}

if (-not (Test-Path $LogDir)) {
    New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
}
Set-Content -Path $LogFile -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] Remove-DellApps RMM - $env:COMPUTERNAME"

Write-Log "START: Remove Dell apps on $env:COMPUTERNAME"

# Load config
if (-not (Test-Path $ConfigPath)) {
    Write-Log "FAIL: Config not found at $ConfigPath"
    exit 1
}

try {
    $config = (Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json).apps
    if (-not $Mode) { $Mode = $config.mode }
    $Mode = $Mode.ToLower()
    $includeNames = @($config.include | ForEach-Object { $_.name })
    $excludeNames = @($config.exclude | ForEach-Object { $_.name })
    Write-Log "INFO: Config loaded, mode=$($Mode.ToUpper())"
}
catch {
    Write-Log "FAIL: Config parse error - $($_.Exception.Message)"
    exit 1
}

# Discover
$dellApps = @()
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
        Select-Object DisplayName, UninstallString

    if ($found) { $dellApps += $found }
}
$dellApps = $dellApps | Sort-Object DisplayName -Unique

if ($dellApps.Count -eq 0) {
    Write-Log "RESULT: No Dell apps found"
    exit 2
}

# Filter
$appsToRemove = @()
foreach ($app in $dellApps) {
    $matchesInclude = $false
    $matchesExclude = $false

    foreach ($name in $includeNames) {
        if ($app.DisplayName -match [regex]::Escape($name)) { $matchesInclude = $true; break }
    }
    foreach ($name in $excludeNames) {
        if ($app.DisplayName -match [regex]::Escape($name)) { $matchesExclude = $true; break }
    }

    if ($Mode -eq "include" -and $matchesInclude) { $appsToRemove += $app }
    elseif ($Mode -eq "exclude" -and -not $matchesExclude) { $appsToRemove += $app }

    if ($matchesExclude) {
        Write-Log "KEEP: $($app.DisplayName)"
    }
}

if ($appsToRemove.Count -eq 0) {
    Write-Log "RESULT: No apps match removal criteria"
    exit 2
}

# Remove
$successCount = 0
$failCount    = 0

foreach ($app in $appsToRemove) {
    Write-Log "REMOVE: $($app.DisplayName)"

    try {
        $us = $app.UninstallString

        if ($us -match "msiexec") {
            $guid = $us -replace ".*(\{[0-9A-Fa-f-]+\}).*", '$1'
            if ($guid -match "^\{") {
                Start-Process -FilePath "msiexec.exe" -ArgumentList "/x $guid /qn /norestart" -Wait -NoNewWindow
            }
            else { throw "Could not extract GUID from: $us" }
        }
        elseif ($us -match '^"(.+?)"(.*)$') {
            $args = ($matches[2].Trim() + " /quiet /norestart").Trim()
            Start-Process -FilePath $matches[1] -ArgumentList $args -Wait -NoNewWindow
        }
        else {
            Start-Process -FilePath "cmd.exe" -ArgumentList "/c `"$us /quiet /norestart`"" -Wait -NoNewWindow
        }

        Write-Log "PASS: $($app.DisplayName) removed"
        $successCount++
    }
    catch {
        Write-Log "FAIL: $($app.DisplayName) - $($_.Exception.Message)"
        $failCount++
    }
}

# Result
if ($failCount -gt 0 -and $successCount -gt 0) { $ExitCode = 3 }
elseif ($failCount -gt 0) { $ExitCode = 1 }

Write-Log "RESULT: Removed=$successCount Failed=$failCount (exit code $ExitCode)"
Write-Log "END: Log saved to $LogFile"
exit $ExitCode
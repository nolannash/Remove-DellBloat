<#
.SYNOPSIS
    Stops and disables Dell services. RMM-optimized, no confirmation prompt.

.DESCRIPTION
    Reads config, discovers Dell services, and disables them without interactive confirmation.

    Exit Codes:
        0 = All targeted services disabled successfully
        1 = Script or config error
        2 = No Dell services found matching criteria
        3 = Partial success (some disable operations failed)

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
$LogFile = Join-Path $LogDir "Disable-DellServices_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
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
Set-Content -Path $LogFile -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] Disable-DellServices RMM - $env:COMPUTERNAME"

Write-Log "START: Disable Dell services on $env:COMPUTERNAME"

# Load config
if (-not (Test-Path $ConfigPath)) {
    Write-Log "FAIL: Config not found at $ConfigPath"
    exit 1
}

try {
    $config = (Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json).services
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
$allDellServices = Get-Service -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match "Dell" -or $_.DisplayName -match "Dell" }

if (-not $allDellServices -or $allDellServices.Count -eq 0) {
    Write-Log "RESULT: No Dell services found"
    exit 2
}

# Filter
$servicesToDisable = @()
foreach ($svc in $allDellServices) {
    $matchesInclude = $false
    $matchesExclude = $false

    foreach ($name in $includeNames) {
        $escaped = [regex]::Escape($name)
        if ($svc.Name -match $escaped -or $svc.DisplayName -match $escaped) { $matchesInclude = $true; break }
    }
    foreach ($name in $excludeNames) {
        $escaped = [regex]::Escape($name)
        if ($svc.Name -match $escaped -or $svc.DisplayName -match $escaped) { $matchesExclude = $true; break }
    }

    if ($Mode -eq "include" -and $matchesInclude) { $servicesToDisable += $svc }
    elseif ($Mode -eq "exclude" -and -not $matchesExclude) { $servicesToDisable += $svc }

    if ($matchesExclude) {
        Write-Log "KEEP: $($svc.DisplayName) [$($svc.Name)]"
    }
}

$servicesToDisable = $servicesToDisable | Sort-Object Name -Unique

if ($servicesToDisable.Count -eq 0) {
    Write-Log "RESULT: No services match disable criteria"
    exit 2
}

# Disable
$successCount = 0
$failCount    = 0

foreach ($svc in $servicesToDisable) {
    Write-Log "DISABLE: $($svc.DisplayName) [$($svc.Name)] - Status: $($svc.Status)"

    try {
        if ($svc.Status -eq "Running") {
            Stop-Service -Name $svc.Name -Force -ErrorAction Stop
        }
        Set-Service -Name $svc.Name -StartupType Disabled -ErrorAction Stop

        Write-Log "PASS: $($svc.DisplayName) stopped and disabled"
        $successCount++
    }
    catch {
        Write-Log "FAIL: $($svc.DisplayName) - $($_.Exception.Message)"
        $failCount++
    }
}

# Result
if ($failCount -gt 0 -and $successCount -gt 0) { $ExitCode = 3 }
elseif ($failCount -gt 0) { $ExitCode = 1 }

Write-Log "RESULT: Disabled=$successCount Failed=$failCount (exit code $ExitCode)"
Write-Log "END: Log saved to $LogFile"
exit $ExitCode
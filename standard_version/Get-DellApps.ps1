<#
.SYNOPSIS
    Discovers all Dell applications installed on the system.

.DESCRIPTION
    Scans the 32-bit and 64-bit uninstall registry keys for Dell-related software.
    Displays results in the console and exports a CSV to the outputs folder.

    Does NOT use Win32_Product WMI class, which is slow and can trigger MSI
    consistency checks / repairs on every installed product.

.NOTES
    Author:         Nash Consulting
    Requires:       PowerShell 5.1+, Administrator privileges
    Compatibility:  Windows 10/11

.LINK
    https://github.com/nolannash/Remove-DellBloat
#>

#Requires -RunAsAdministrator

# --- Configuration ---
$LogDir = Join-Path $PSScriptRoot "outputs"
$Timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'

# --- Initialize ---

if (-not (Test-Path $LogDir)) {
    New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
}

Write-Host ""
Write-Host "Get-DellApps - Dell Application Discovery" -ForegroundColor Green
Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host "Computer: $env:COMPUTERNAME | Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Host ""

# --- Scan Registry ---

Write-Host "Scanning registry for Dell applications..." -ForegroundColor Cyan

$dellApps = @()

# Both 32-bit and 64-bit uninstall registry paths
$regPaths = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

foreach ($path in $regPaths) {
    $apps = Get-ItemProperty $path -ErrorAction SilentlyContinue |
        Where-Object {
            $_.DisplayName -match "Dell" -and
            -not [string]::IsNullOrWhiteSpace($_.UninstallString)
        } |
        Select-Object DisplayName, DisplayVersion, Publisher, UninstallString,
            @{N = "InstallLocation"; E = { $_.InstallLocation } },
            @{N = "RegistryPath"; E = { $_.PSPath -replace 'Microsoft\.PowerShell\.Core\\Registry::', '' } }

    if ($apps) { $dellApps += $apps }
}

# Deduplicate by DisplayName (same app can appear in both 32 and 64-bit paths)
$dellApps = $dellApps | Sort-Object DisplayName -Unique

# --- Display Results ---

if ($dellApps.Count -eq 0) {
    Write-Host "No Dell applications found." -ForegroundColor Yellow
    Write-Host ""
    exit 0
}

Write-Host "Found $($dellApps.Count) Dell application(s):" -ForegroundColor Green
Write-Host ""

foreach ($app in $dellApps) {
    # Check if install directory actually exists
    $installed = $app.InstallLocation -and (Test-Path $app.InstallLocation)
    $statusText  = if ($installed) { "Installed" } else { "Registry only" }
    $statusColor = if ($installed) { 'Green' }    else { 'Yellow' }

    Write-Host "  $($app.DisplayName)" -ForegroundColor White
    Write-Host "    Version:  $($app.DisplayVersion)" -ForegroundColor Gray
    Write-Host "    Status:   $statusText" -ForegroundColor $statusColor
    Write-Host ""
}

# --- Export CSV ---

$csvPath = Join-Path $LogDir "DellApps_$Timestamp.csv"
$dellApps | Select-Object DisplayName, DisplayVersion, Publisher, InstallLocation |
    Export-Csv -Path $csvPath -NoTypeInformation

Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host "  Total: $($dellApps.Count) Dell application(s)" -ForegroundColor White
Write-Host "  CSV:   $csvPath" -ForegroundColor Cyan
Write-Host ""
<#
.SYNOPSIS
    Discovers all Dell services on the system.

.DESCRIPTION
    Identifies Dell-related Windows services by scanning service names and display
    names. Retrieves additional details (executable path, description) via CIM.
    Displays results and exports a CSV.

    Uses Get-CimInstance instead of the deprecated Get-WmiObject.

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
Write-Host "Get-DellServices - Dell Service Discovery" -ForegroundColor Green
Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host "Computer: $env:COMPUTERNAME | Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Host ""

# --- Scan Services ---

Write-Host "Scanning for Dell services..." -ForegroundColor Cyan

$dellServices = Get-Service -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match "Dell" -or $_.DisplayName -match "Dell" }

if (-not $dellServices -or $dellServices.Count -eq 0) {
    Write-Host "No Dell services found." -ForegroundColor Yellow
    Write-Host ""
    exit 0
}

# Enrich with CIM data (path, description)
$serviceDetails = foreach ($svc in $dellServices) {
    $cimData = Get-CimInstance -ClassName Win32_Service -Filter "Name='$($svc.Name)'" -ErrorAction SilentlyContinue

    [PSCustomObject]@{
        Name        = $svc.Name
        DisplayName = $svc.DisplayName
        Status      = [string]$svc.Status
        StartType   = [string]$svc.StartType
        PathName    = if ($cimData) { $cimData.PathName } else { "N/A" }
        Description = if ($cimData) { $cimData.Description } else { "N/A" }
    }
}

# --- Display Results ---

Write-Host "Found $($serviceDetails.Count) Dell service(s):" -ForegroundColor Green
Write-Host ""

foreach ($svc in $serviceDetails) {
    $statusColor = switch ($svc.Status) {
        "Running" { 'Green' }
        "Stopped" { 'Red' }
        default   { 'Yellow' }
    }

    $startColor = switch ($svc.StartType) {
        "Disabled"  { 'Red' }
        "Manual"    { 'Yellow' }
        "Automatic" { 'Green' }
        default     { 'White' }
    }

    Write-Host "  $($svc.DisplayName)" -ForegroundColor White
    Write-Host "    Service:    $($svc.Name)" -ForegroundColor Gray
    Write-Host "    Status:     $($svc.Status)" -ForegroundColor $statusColor
    Write-Host "    Start Type: $($svc.StartType)" -ForegroundColor $startColor
    Write-Host "    Path:       $($svc.PathName)" -ForegroundColor DarkGray
    Write-Host ""
}

# --- Summary ---

$running  = @($serviceDetails | Where-Object { $_.Status -eq "Running" }).Count
$stopped  = @($serviceDetails | Where-Object { $_.Status -eq "Stopped" }).Count
$disabled = @($serviceDetails | Where-Object { $_.StartType -eq "Disabled" }).Count

# --- Export CSV ---

$csvPath = Join-Path $LogDir "DellServices_$Timestamp.csv"
$serviceDetails | Export-Csv -Path $csvPath -NoTypeInformation

Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host "  Total: $($serviceDetails.Count) | Running: $running | Stopped: $stopped | Disabled: $disabled"
Write-Host "  CSV:   $csvPath" -ForegroundColor Cyan
Write-Host ""
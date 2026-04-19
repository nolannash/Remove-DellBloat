<#
.SYNOPSIS
    Discovers Dell services. RMM-optimized output.

.DESCRIPTION
    Scans for Dell-related Windows services. No colors, timestamped output.

    Exit Codes:
        0 = Dell services found and reported
        1 = Script error
        2 = No Dell services found

.NOTES
    Author:         Nash Consulting
    Requires:       PowerShell 5.1+, Administrator privileges
    Compatibility:  Windows 10/11

.LINK
    https://github.com/nolannash/Remove-DellBloat
#>

#Requires -RunAsAdministrator

$LogDir  = Join-Path $PSScriptRoot "outputs"
$LogFile = Join-Path $LogDir "Get-DellServices_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"

function Write-Log {
    param([string]$Message)
    $line = "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Message"
    Write-Output $line
    Add-Content -Path $LogFile -Value $line
}

if (-not (Test-Path $LogDir)) {
    New-Item -Path $LogDir -ItemType Directory -Force | Out-Null
}
Set-Content -Path $LogFile -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] Get-DellServices RMM - $env:COMPUTERNAME"

Write-Log "START: Dell service discovery on $env:COMPUTERNAME"

$dellServices = Get-Service -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match "Dell" -or $_.DisplayName -match "Dell" }

if (-not $dellServices -or $dellServices.Count -eq 0) {
    Write-Log "RESULT: No Dell services found"
    Write-Log "END: Log saved to $LogFile"
    exit 2
}

# Collect details via CIM
$details = foreach ($svc in $dellServices) {
    $cim = Get-CimInstance -ClassName Win32_Service -Filter "Name='$($svc.Name)'" -ErrorAction SilentlyContinue

    [PSCustomObject]@{
        Name        = $svc.Name
        DisplayName = $svc.DisplayName
        Status      = [string]$svc.Status
        StartType   = [string]$svc.StartType
        PathName    = if ($cim) { $cim.PathName } else { "N/A" }
    }
}

foreach ($svc in $details) {
    Write-Log "SERVICE: $($svc.DisplayName) | Name: $($svc.Name) | Status: $($svc.Status) | StartType: $($svc.StartType)"
}

$running  = @($details | Where-Object { $_.Status -eq "Running" }).Count
$stopped  = @($details | Where-Object { $_.Status -eq "Stopped" }).Count
$disabled = @($details | Where-Object { $_.StartType -eq "Disabled" }).Count

# Export CSV
$csvPath = Join-Path $LogDir "DellServices_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
$details | Export-Csv -Path $csvPath -NoTypeInformation
Write-Log "INFO: CSV exported to $csvPath"

Write-Log "RESULT: Found $($details.Count) service(s) | Running: $running | Stopped: $stopped | Disabled: $disabled"
Write-Log "END: Log saved to $LogFile"
exit 0
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Lists all Dell applications installed on the machine
.DESCRIPTION
    Scans registry and WMI for Dell-related software installations
#>

Write-Host "Scanning for Dell applications..." -ForegroundColor Cyan
Write-Host ("-" * 80) -ForegroundColor Gray

$dellApps = @()

# Check both 32-bit and 64-bit registry paths
$regPaths = @(
  "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
  "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
)

foreach ($path in $regPaths) {
  try {
    $apps = Get-ItemProperty $path -ErrorAction SilentlyContinue | 
    Where-Object { 
      $_.DisplayName -match "Dell" -and 
      $_.UninstallString -ne $null -and
      $_.UninstallString -ne ""
    } |
    Select-Object DisplayName, DisplayVersion, Publisher, UninstallString, 
    @{N = "InstallLocation"; E = { $_.InstallLocation } }
    $dellApps += $apps
  }
  catch {
    # Silently continue if path doesn't exist
  }
}

# Get from WMI as alternative source
try {
  $wmiApps = Get-WmiObject -Class Win32_Product -ErrorAction SilentlyContinue | 
  Where-Object { $_.Vendor -match "Dell" -or $_.Name -match "Dell" } |
  Select-Object @{N = "DisplayName"; E = { $_.Name } }, 
  @{N = "DisplayVersion"; E = { $_.Version } }, 
  @{N = "Publisher"; E = { $_.Vendor } },
  @{N = "UninstallString"; E = { "" } }
  $dellApps += $wmiApps
}
catch {
  Write-Warning "Could not query WMI for additional apps"
}

# Remove duplicates and sort
$dellApps = $dellApps | Sort-Object DisplayName -Unique

if ($dellApps.Count -eq 0) {
  Write-Host "No Dell applications found on this system." -ForegroundColor Yellow
}
else {
  Write-Host "Found $($dellApps.Count) Dell application(s):`n" -ForegroundColor Green
    
  $dellApps | ForEach-Object {
    Write-Host "Name:      " -NoNewline -ForegroundColor White
    Write-Host $_.DisplayName -ForegroundColor Cyan
    Write-Host "Version:   " -NoNewline -ForegroundColor White
    Write-Host $_.DisplayVersion -ForegroundColor Gray
    Write-Host "Publisher: " -NoNewline -ForegroundColor White
    Write-Host $_.Publisher -ForegroundColor Gray
        
    # Validate if actually installed
    if ($_.InstallLocation -and (Test-Path $_.InstallLocation)) {
      Write-Host "Status:    " -NoNewline -ForegroundColor White
      Write-Host "INSTALLED" -ForegroundColor Green
    }
    else {
      Write-Host "Status:    " -NoNewline -ForegroundColor White
      Write-Host "REGISTRY ENTRY ONLY (may not be installed)" -ForegroundColor Yellow
    }
    Write-Host ""
  }
    
  # Export to CSV
  $logsLocation = "C:\TSLogs"
  if (-not (Test-Path -Path "$logsLocation\DellBloat")) {
    New-Item -Path $logsLocation -ItemType Directory -Name "DellBloat" | Out-Null
  }
  $exportPath = "$logsLocation\DellBloat\DellApps_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
  $dellApps | Export-Csv -Path $exportPath -NoTypeInformation
  Write-Host "Results exported to: $exportPath" -ForegroundColor Green
}

Write-Host ("-" * 80) -ForegroundColor Gray
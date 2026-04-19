#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Lists all Dell services active on the machine
.DESCRIPTION
    Identifies and displays all Dell-related services and their current status
#>

Write-Host "Scanning for Dell services..." -ForegroundColor Cyan
Write-Host ("-" * 80) -ForegroundColor Gray

# Get all services with Dell in name or display name
$dellServices = Get-Service -ErrorAction SilentlyContinue | Where-Object { 
  $_.Name -match "Dell" -or 
  $_.DisplayName -match "Dell" 
} 2>$null

# Get additional details from WMI
$serviceDetails = @()
foreach ($service in $dellServices) {
  try {
    $wmiService = Get-WmiObject Win32_Service -Filter "Name='$($service.Name)'" -ErrorAction SilentlyContinue
        
    $details = [PSCustomObject]@{
      Name        = $service.Name
      DisplayName = $service.DisplayName
      Status      = $service.Status
      StartType   = $service.StartType
      PathName    = $wmiService.PathName
      Description = $wmiService.Description
    }
    $serviceDetails += $details
  }
  catch {
    Write-Warning "Could not get details for service: $($service.Name)"
  }
}

if ($serviceDetails.Count -eq 0) {
  Write-Host "No Dell services found on this system." -ForegroundColor Yellow
}
else {
  Write-Host "Found $($serviceDetails.Count) Dell service(s):`n" -ForegroundColor Green
    
  foreach ($svc in $serviceDetails) {
    $statusColor = switch ($svc.Status) {
      "Running" { "Green" }
      "Stopped" { "Red" }
      default { "Yellow" }
    }
        
    Write-Host "Service Name: " -NoNewline -ForegroundColor White
    Write-Host $svc.Name -ForegroundColor Cyan
    Write-Host "Display Name: " -NoNewline -ForegroundColor White
    Write-Host $svc.DisplayName -ForegroundColor Gray
    Write-Host "Status:       " -NoNewline -ForegroundColor White
    Write-Host $svc.Status -ForegroundColor $statusColor
    Write-Host "Start Type:   " -NoNewline -ForegroundColor White
    Write-Host $svc.StartType -ForegroundColor Gray
    Write-Host "Path:         " -NoNewline -ForegroundColor White
    Write-Host $svc.PathName -ForegroundColor DarkGray
    Write-Host ""
  }
    
  # Summary by status
  Write-Host ("-" * 80) -ForegroundColor Gray
  Write-Host "Summary:" -ForegroundColor White
  $running = ($serviceDetails | Where-Object { $_.Status -eq "Running" }).Count
  $stopped = ($serviceDetails | Where-Object { $_.Status -eq "Stopped" }).Count
  Write-Host "  Running: $running" -ForegroundColor Green
  Write-Host "  Stopped: $stopped" -ForegroundColor Red
    
  # Export to CSV
  $logsLocation = "C:\TSLogs"
  if (-not (Test-Path -Path "$logsLocation\DellBloat")) {
    New-Item -Path $logsLocation -ItemType Directory -Name "DellBloat" | Out-Null
  }
  $exportPath = "$logsLocation\DellBloat\DellServices_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
  $serviceDetails | Export-Csv -Path $exportPath -NoTypeInformation
  Write-Host "`nResults exported to: $exportPath" -ForegroundColor Green
}

Write-Host ("-" * 80) -ForegroundColor Gray
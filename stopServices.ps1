#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Disables Dell services based on a hardcoded list
.DESCRIPTION
    Stops and disables Dell services while optionally protecting critical ones
.NOTES
    Modify the service lists as needed for your environment
#>

# CONFIGURATION
$disableAllDellServices = $false  # If true, disables ALL Dell services except protected ones
$useTargetList = $true            # If true, only disables services in the target list

# Specific services to disable (used when $useTargetList = $true)
$servicesToDisable = @(
  "DellClientManagementService",
  "Dell Hardware Support",
  "SupportAssistAgent",
  "Dell SupportAssist Remediation",
  "Dell SupportAssist OS Recovery",
  "DDVCollectorSvcApi",
  "DDVDataCollector",
  "DDVRulesProcessor",
  "DellUpdate",
  "DellUpdateService",
  "Dell Customer Connect",
  "DellOptimizer",
  "Dell Optimizer Service",
  "Dell Peripheral Manager Service",
  "Dell Power Manager Service",
  "Dell Display Manager Service",
  "AESTFilters",
  "DellTrustedDevice"
)

# Services to protect from being disabled (always preserved)
$protectedServices = @(
  "Dell BIOS Update Service"  # Add any critical services here
)

Write-Host "Dell Service Disable Tool" -ForegroundColor Cyan
Write-Host ("=" * 80) -ForegroundColor Gray
Write-Host ""

if ($disableAllDellServices -and $useTargetList) {
  Write-Host "WARNING: Both flags are true. Using target list only." -ForegroundColor Yellow
  $disableAllDellServices = $false
}

# Get all Dell services
Write-Host "Scanning for Dell services..." -ForegroundColor Yellow
$allDellServices = Get-Service | Where-Object { 
  $_.Name -match "Dell" -or $_.DisplayName -match "Dell" 
}

if ($allDellServices.Count -eq 0) {
  Write-Host "No Dell services found on this system." -ForegroundColor Yellow
  exit 0
}

Write-Host "Found $($allDellServices.Count) Dell service(s)" -ForegroundColor Green
Write-Host ""

# Build list of services to disable
$servicesToProcess = @()

if ($disableAllDellServices) {
  Write-Host "Mode: Disable ALL Dell services (except protected)" -ForegroundColor Cyan
  foreach ($service in $allDellServices) {
    $isProtected = $false
    foreach ($protected in $protectedServices) {
      if ($service.DisplayName -match [regex]::Escape($protected) -or 
        $service.Name -match [regex]::Escape($protected)) {
        $isProtected = $true
        Write-Host "  Protecting: $($service.DisplayName)" -ForegroundColor Green
        break
      }
    }
    if (-not $isProtected) {
      $servicesToProcess += $service
    }
  }
}
elseif ($useTargetList) {
  Write-Host "Mode: Disable specific services from target list" -ForegroundColor Cyan
  foreach ($service in $allDellServices) {
    foreach ($target in $servicesToDisable) {
      if ($service.DisplayName -match [regex]::Escape($target) -or 
        $service.Name -match [regex]::Escape($target)) {
        # Check if protected
        $isProtected = $false
        foreach ($protected in $protectedServices) {
          if ($service.DisplayName -match [regex]::Escape($protected) -or 
            $service.Name -match [regex]::Escape($protected)) {
            $isProtected = $true
            Write-Host "  Protecting: $($service.DisplayName)" -ForegroundColor Green
            break
          }
        }
        if (-not $isProtected) {
          $servicesToProcess += $service
        }
        break
      }
    }
  }
}

# Remove duplicates
$servicesToProcess = $servicesToProcess | Sort-Object Name -Unique

Write-Host ""
if ($servicesToProcess.Count -eq 0) {
  Write-Host "No services match the criteria for disabling." -ForegroundColor Yellow
  exit 0
}

# Display services to be disabled
Write-Host "The following $($servicesToProcess.Count) service(s) will be stopped and disabled:" -ForegroundColor Yellow
foreach ($svc in $servicesToProcess) {
  $statusColor = if ($svc.Status -eq "Running") { "Red" } else { "DarkYellow" }
  Write-Host "  - $($svc.DisplayName) [$($svc.Name)] - " -NoNewline -ForegroundColor White
  Write-Host $svc.Status -ForegroundColor $statusColor
}
Write-Host ""

$confirmation = Read-Host "Type 'YES' to proceed"
if ($confirmation -ne "YES") {
  Write-Host "Operation cancelled." -ForegroundColor Yellow
  exit 0
}

Write-Host ""
Write-Host "Processing services..." -ForegroundColor Cyan
Write-Host ("-" * 80) -ForegroundColor Gray

# Setup logging
$logsLocation = "C:\TSLogs"
if (-not (Test-Path -Path "$logsLocation\DellBloat")) {
  New-Item -Path $logsLocation -ItemType Directory -Name "DellBloat" | Out-Null
}
$logFile = "$logsLocation\DellBloat\DisableServicesLog_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
"Dell Service Disable Log - $(Get-Date)" | Out-File -FilePath $logFile
"=" * 80 | Out-File -FilePath $logFile -Append

$successCount = 0
$failCount = 0

foreach ($service in $servicesToProcess) {
  Write-Host "Processing: $($service.DisplayName) [$($service.Name)]" -ForegroundColor Yellow
  "Processing: $($service.DisplayName) [$($service.Name)]" | Out-File -FilePath $logFile -Append
    
  try {
    # Stop service if running
    if ($service.Status -eq "Running") {
      Write-Host "  Stopping service..." -ForegroundColor White
      "  Stopping service..." | Out-File -FilePath $logFile -Append
      Stop-Service -Name $service.Name -Force -ErrorAction Stop
      Start-Sleep -Seconds 1
    }
        
    # Disable service
    Write-Host "  Disabling service..." -ForegroundColor White
    "  Disabling service..." | Out-File -FilePath $logFile -Append
    Set-Service -Name $service.Name -StartupType Disabled -ErrorAction Stop
        
    Write-Host "  SUCCESS" -ForegroundColor Green
    "  Result: SUCCESS" | Out-File -FilePath $logFile -Append
    $successCount++
  }
  catch {
    Write-Host "  FAILED: $($_.Exception.Message)" -ForegroundColor Red
    "  Result: FAILED - $($_.Exception.Message)" | Out-File -FilePath $logFile -Append
    $failCount++
  }
}

Write-Host ""
Write-Host ("=" * 80) -ForegroundColor Gray
Write-Host "Operation complete!" -ForegroundColor Cyan
Write-Host "  Successfully disabled: $successCount" -ForegroundColor Green
Write-Host "  Failed:                $failCount" -ForegroundColor Red
Write-Host ""
Write-Host "Log saved to: $logFile" -ForegroundColor Cyan

if ($successCount -gt 0) {
  Write-Host "Services have been disabled. They will not start on next boot." -ForegroundColor Green
  Write-Host "A system restart is recommended." -ForegroundColor Yellow
}

# Write summary to log
"" | Out-File -FilePath $logFile -Append
"=" * 80 | Out-File -FilePath $logFile -Append
"Summary:" | Out-File -FilePath $logFile -Append
"  Successfully disabled: $successCount" | Out-File -FilePath $logFile -Append
"  Failed:                $failCount" | Out-File -FilePath $logFile -Append
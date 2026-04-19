#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Uninstalls Dell applications based on include/exclude lists
.DESCRIPTION
    Removes Dell software from the system using hardcoded lists
.NOTES
    Modify the $appsToInclude or $appsToExclude arrays as needed
#>

# CONFIGURATION - Choose your approach (set one to $true, other to $false)
$useIncludeList = $false  # If true, only uninstall apps in the include list
$useExcludeList = $true   # If true, uninstall all Dell apps EXCEPT those in exclude list

# Apps to specifically target for removal (used when $useIncludeList = $true)
$appsToInclude = @(
  "Dell SupportAssist",
  "Dell SupportAssist OS Recovery",
  "Dell Digital Delivery",
  "Dell Customer Connect",
  "DellTypeCStatus",
  "Dell Peripheral Manager",
  "Dell Power Manager",
  "Dell Display Manager",
  "Dell Optimizer"
)

# Apps to keep/protect (used when $useExcludeList = $true)
$appsToExclude = @(
  "Dell Trusted Device",
  "Dell Command | Update",
  "Dell BIOS Update"
)

Write-Host "Dell Application Uninstaller" -ForegroundColor Cyan
Write-Host ("=" * 80) -ForegroundColor Gray
Write-Host ""

if ($useIncludeList -eq $useExcludeList) {
  Write-Host "ERROR: Set either useIncludeList or useExcludeList to true, not both or neither" -ForegroundColor Red
  exit 1
}

# Get all Dell apps
Write-Host "Scanning for Dell applications..." -ForegroundColor Yellow
$allDellApps = @()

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
    Select-Object DisplayName, UninstallString, PSPath, 
    @{N = "InstallLocation"; E = { $_.InstallLocation } }
    $allDellApps += $apps
  }
  catch {
    # Silently continue
  }
}

# Filter based on include/exclude list
$appsToUninstall = @()

if ($useIncludeList) {
  Write-Host "Using INCLUDE list mode - only removing specified apps" -ForegroundColor Cyan
  foreach ($app in $allDellApps) {
    foreach ($include in $appsToInclude) {
      if ($app.DisplayName -match [regex]::Escape($include)) {
        $appsToUninstall += $app
        break
      }
    }
  }
}
elseif ($useExcludeList) {
  Write-Host "Using EXCLUDE list mode - removing all Dell apps except protected ones" -ForegroundColor Cyan
  foreach ($app in $allDellApps) {
    $shouldExclude = $false
    foreach ($exclude in $appsToExclude) {
      if ($app.DisplayName -match [regex]::Escape($exclude)) {
        $shouldExclude = $true
        Write-Host "  Protecting: $($app.DisplayName)" -ForegroundColor Green
        break
      }
    }
    if (-not $shouldExclude) {
      $appsToUninstall += $app
    }
  }
}

Write-Host ""
if ($appsToUninstall.Count -eq 0) {
  Write-Host "No Dell applications found matching criteria." -ForegroundColor Yellow
  exit 0
}

# Display apps to be uninstalled
Write-Host "The following $($appsToUninstall.Count) application(s) will be uninstalled:" -ForegroundColor Yellow
foreach ($app in $appsToUninstall) {
  $statusIndicator = if ($app.InstallLocation -and (Test-Path $app.InstallLocation)) {
    "[INSTALLED]"
  }
  else {
    "[REGISTRY ONLY - May fail]"
  }
  Write-Host "  - $($app.DisplayName) " -NoNewline -ForegroundColor Red
  Write-Host $statusIndicator -ForegroundColor DarkYellow
}
Write-Host ""

$confirmation = Read-Host "Type 'YES' to proceed with uninstallation"
if ($confirmation -ne "YES") {
  Write-Host "Uninstallation cancelled." -ForegroundColor Yellow
  exit 0
}

Write-Host ""
Write-Host "Beginning uninstallation..." -ForegroundColor Cyan
Write-Host ("-" * 80) -ForegroundColor Gray

# Setup logging
$logsLocation = "C:\TSLogs"
if (-not (Test-Path -Path "$logsLocation\DellBloat")) {
  New-Item -Path $logsLocation -ItemType Directory -Name "DellBloat" | Out-Null
}
$logFile = "$logsLocation\DellBloat\UninstallLog_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
"Dell Application Uninstall Log - $(Get-Date)" | Out-File -FilePath $logFile
"=" * 80 | Out-File -FilePath $logFile -Append

$successCount = 0
$failCount = 0

foreach ($app in $appsToUninstall) {
  Write-Host "Uninstalling: $($app.DisplayName)..." -ForegroundColor Yellow
  "Processing: $($app.DisplayName)" | Out-File -FilePath $logFile -Append
    
  if ($app.UninstallString) {
    try {
      $uninstallStr = $app.UninstallString
            
      # Handle MsiExec uninstallers
      if ($uninstallStr -match "msiexec") {
        $guid = $uninstallStr -replace ".*({.*?}).*", '$1'
        $msiArguments = "/x $guid /qn /norestart"
        Start-Process -FilePath "msiexec.exe" -ArgumentList $msiArguments -Wait -NoNewWindow
      }
      # Handle standard exe uninstallers
      else {
        if ($uninstallStr -match '^"(.+?)"(.*)$') {
          $exePath = $matches[1]
          $exeArguments = $matches[2].Trim()
          if ($exeArguments) {
            $exeArguments = "$exeArguments /quiet /norestart"
          }
          else {
            $exeArguments = "/quiet /norestart"
          }
          Start-Process -FilePath $exePath -ArgumentList $exeArguments -Wait -NoNewWindow
        }
        else {
          $commandLine = "$uninstallStr /quiet /norestart"
          Start-Process -FilePath "cmd.exe" -ArgumentList "/c `"$commandLine`"" -Wait -NoNewWindow
        }
      }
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
  else {
    Write-Host "  SKIPPED: No uninstall string found" -ForegroundColor DarkYellow
    "  Result: SKIPPED - No uninstall string" | Out-File -FilePath $logFile -Append
    $failCount++
  }
}

Write-Host ""
Write-Host ("=" * 80) -ForegroundColor Gray
Write-Host "Uninstallation complete!" -ForegroundColor Cyan
Write-Host "  Success: $successCount" -ForegroundColor Green
Write-Host "  Failed:  $failCount" -ForegroundColor Red
Write-Host ""
Write-Host "Log saved to: $logFile" -ForegroundColor Cyan
Write-Host "A system restart may be required for changes to take full effect." -ForegroundColor Yellow

# Write summary to log
"" | Out-File -FilePath $logFile -Append
"=" * 80 | Out-File -FilePath $logFile -Append
"Summary:" | Out-File -FilePath $logFile -Append
"  Success: $successCount" | Out-File -FilePath $logFile -Append
"  Failed:  $failCount" | Out-File -FilePath $logFile -Append
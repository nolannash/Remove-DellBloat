# Remove-DellBloat

PowerShell toolkit for discovering, removing, and disabling Dell bloatware on Windows endpoints. Config-driven with include/exclude lists, available in both interactive (standalone) and RMM-deployable versions.

## Project Structure

```
Remove-DellBloat/
├── README.md
├── LICENSE
├── .gitignore
├── config/
│   └── dell-bloat-config.json       # Shared config (app + service lists)
├── standard_version/
│   ├── Get-DellApps.ps1             # Discover Dell applications
│   ├── Get-DellServices.ps1         # Discover Dell services
│   ├── Remove-DellApps.ps1          # Remove Dell applications
│   ├── Disable-DellServices.ps1     # Stop and disable Dell services
│   └── outputs/                     # Logs and CSV exports
└── RMM_version/
    ├── Get-DellApps.RMM.ps1         # Discover apps (RMM output)
    ├── Get-DellServices.RMM.ps1     # Discover services (RMM output)
    ├── Remove-DellApps.RMM.ps1      # Remove apps (no confirmation)
    ├── Disable-DellServices.RMM.ps1 # Disable services (no confirmation)
    └── outputs/                     # Logs and CSV exports
```

## Scripts

### Discovery Scripts

Non-destructive — safe to run anytime to audit what's on a system.

| Script | Description |
|--------|-------------|
| `Get-DellApps` | Scans 32-bit and 64-bit uninstall registry keys for Dell applications. Exports CSV. |
| `Get-DellServices` | Lists all Dell services with status, start type, and executable path via CIM. Exports CSV. |

### Action Scripts

Destructive — these modify the system. Standard versions require interactive confirmation.

| Script | Description |
|--------|-------------|
| `Remove-DellApps` | Uninstalls Dell applications using their registered uninstall strings (MSI or EXE). |
| `Disable-DellServices` | Stops running Dell services and sets them to Disabled startup type. |

### Standard vs. RMM

| Feature | Standard | RMM |
|---------|----------|-----|
| Colors | Yes | No |
| Confirmation prompt | Yes (`Type 'YES'`) | No (executes immediately) |
| Output | `Write-Host` | `Write-Output` (captured by RMM) |
| Exit codes | No | Yes |
| Config | Shared `config/` | Shared `config/` |

## Configuration

All include/exclude lists are defined in `config/dell-bloat-config.json`. Both standard and RMM versions read from the same config.

### Modes

- **Exclude mode** (default): Removes/disables ALL Dell items EXCEPT those in the exclude list. Best for aggressive cleanup.
- **Include mode**: ONLY removes/disables items explicitly listed. Best for surgical removal.

The mode is set per-section (apps and services independently) in the config file, and can be overridden at runtime:

```powershell
# Use include mode regardless of config
.\Remove-DellApps.ps1 -Mode Include

# Use a different config file
.\Remove-DellApps.ps1 -ConfigPath ".\config\custom-config.json"
```

### Config Format

Each entry has a `name` (matched via regex against DisplayName/ServiceName) and metadata fields prefixed with `_` that are ignored by the scripts:

```json
{
  "apps": {
    "mode": "exclude",
    "exclude": [
      {
        "name": "Dell Command | Update",
        "_reason": "Critical for fleet patching."
      }
    ]
  }
}
```

### Default Protected Items

These are in the exclude lists by default and will NOT be removed/disabled:

- **Dell Command | Update** — BIOS and driver update tool, critical for fleet management
- **Dell Trusted Device / DellTrustedDevice** — Security attestation agent for compliance

## RMM Exit Codes

### Discovery Scripts

| Code | Meaning |
|------|---------|
| `0` | Items found and reported |
| `1` | Script error |
| `2` | No items found |

### Action Scripts

| Code | Meaning |
|------|---------|
| `0` | All operations succeeded |
| `1` | Script/config error or all operations failed |
| `2` | No items matched criteria |
| `3` | Partial success (some operations failed) |

## Usage

```powershell
# Discovery (safe, non-destructive)
.\standard_version\Get-DellApps.ps1
.\standard_version\Get-DellServices.ps1

# Removal (interactive confirmation required)
.\standard_version\Remove-DellApps.ps1
.\standard_version\Disable-DellServices.ps1

# RMM deployment (no confirmation)
.\RMM_version\Remove-DellApps.RMM.ps1
.\RMM_version\Disable-DellServices.RMM.ps1
```

All scripts require **Administrator privileges** and **PowerShell 5.1+**.

## Technical Notes

- **No `Win32_Product`**: App discovery uses registry scanning only. The `Win32_Product` WMI class is intentionally avoided because querying it triggers an MSI consistency check on every installed product, which is slow, generates event log noise, and can trigger unwanted repairs.
- **`Get-CimInstance` over `Get-WmiObject`**: Service details use the modern CIM cmdlet. `Get-WmiObject` is deprecated.
- **Independent scripts**: Standard and RMM versions are fully standalone — no shared modules or imports between them.

## License

[MIT](LICENSE)

## Author

**Nash Consulting** — IT/MSP services, systems administration, security, and automation.
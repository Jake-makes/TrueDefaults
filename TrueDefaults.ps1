<#
    True Defaults - interactive Windows privacy / debloat / performance tweaker
    Copyright (C) 2026 Jakob Brodeur

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <https://www.gnu.org/licenses/>.

    USAGE (from an elevated Windows PowerShell 5.1 window):
        powershell -ExecutionPolicy Bypass -File .\TrueDefaults.ps1
#>

#Requires -Version 5.1

$ErrorActionPreference = 'Stop'

# ----------------------------------------------------------------------------
#  Output helpers
# ----------------------------------------------------------------------------
function Write-Detail { param([string]$Msg) Write-Host "   [i] $Msg" -ForegroundColor DarkGray }
function Write-Ok     { param([string]$Msg) Write-Host "   [+] $Msg" -ForegroundColor Green }
function Write-Warn   { param([string]$Msg) Write-Host "   [!] $Msg" -ForegroundColor Yellow }
function Write-Err    { param([string]$Msg) Write-Host "   [x] $Msg" -ForegroundColor Red }
function Write-Section {
    param([string]$Title)
    Write-Host ""
    Write-Host ("=" * 70) -ForegroundColor DarkCyan
    Write-Host "  $Title" -ForegroundColor White
    Write-Host ("=" * 70) -ForegroundColor DarkCyan
}

function Show-Banner {
    $art = @'
 _____                        ____          __                _  _
|_   _| _ __  _   _   ___    |  _ \   ___  / _|  __ _  _   _ | || |_  ___
  | |  | '__|| | | | / _ \   | | | | / _ \| |_  / _` || | | || || __|/ __|
  | |  | |   | |_| ||  __/   | |_| ||  __/|  _|| (_| || |_| || || |_ \__ \
  |_|  |_|    \__,_| \___|   |____/  \___||_|   \__,_| \__,_||_| \__||___/
'@
    Write-Host ""
    Write-Host $art -ForegroundColor Yellow
    Write-Host ""
    Write-Host "                              GNU GPL v3" -ForegroundColor White
    Write-Host ""
    Write-Host "  This program comes with ABSOLUTELY NO WARRANTY. It is free software," -ForegroundColor DarkGray
    Write-Host "  and you are welcome to redistribute it under the terms of the GPL v3." -ForegroundColor DarkGray
    Write-Host ""
}

# ----------------------------------------------------------------------------
#  Registry helpers (verbose: they report old -> new values)
# ----------------------------------------------------------------------------
function Set-RegValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Value,
        [ValidateSet('DWord', 'String', 'QWord')][string]$Type = 'DWord'
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -Path $Path -Force | Out-Null
        Write-Detail "Created key: $Path"
    }
    $old = (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue).$Name
    if ($null -eq $old) { $old = '<not set>' }
    New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
    Write-Detail "$Path\$Name : $old -> $Value ($Type)"
}

function Remove-RegValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name
    )
    $exists = (Test-Path -LiteralPath $Path) -and
              ($null -ne (Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue))
    if ($exists) {
        Remove-ItemProperty -LiteralPath $Path -Name $Name -Force
        Write-Detail "Removed value: $Path\$Name"
    } else {
        Write-Detail "Value not present (nothing to remove): $Path\$Name"
    }
}

# ----------------------------------------------------------------------------
#  Tweak runner: describes the tweak, asks, runs, reports
# ----------------------------------------------------------------------------
$script:ApplyAll = $false
$script:Stats    = @{ Applied = 0; Skipped = 0; Failed = 0 }
$script:BackupDir = $null
$script:Transcribing = $false

function Show-Summary {
    Write-Section "Summary"
    Write-Host ("   Applied : {0}" -f $script:Stats.Applied) -ForegroundColor Green
    Write-Host ("   Skipped : {0}" -f $script:Stats.Skipped) -ForegroundColor Yellow
    Write-Host ("   Failed  : {0}" -f $script:Stats.Failed)  -ForegroundColor Red
    if ($script:BackupDir) { Write-Host "   Backups : $($script:BackupDir)" -ForegroundColor Gray }
    Write-Host ""
    Write-Host "   Some changes only take effect after you sign out or restart." -ForegroundColor Gray
    if ($script:Transcribing) { try { Stop-Transcript | Out-Null } catch {} }
}

function Invoke-Tweak {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][string]$Description,
        [Parameter(Mandatory)][scriptblock]$Action,
        [string]$Warning
    )

    Write-Host ""
    Write-Host ">> $Name" -ForegroundColor Cyan
    Write-Host "   $Description" -ForegroundColor Gray
    if ($Warning) { Write-Warn $Warning }

    if (-not $script:ApplyAll) {
        $choice = $null
        while (-not $choice) {
            $r = (Read-Host "   Apply this tweak? [y]es / [N]o / [a]ll remaining / [q]uit").Trim().ToLower()
            if     ($r -in 'y', 'yes')  { $choice = 'y' }
            elseif ($r -in 'n', 'no', '') { $choice = 'n' }
            elseif ($r -in 'a', 'all')  { $choice = 'y'; $script:ApplyAll = $true
                                          Write-Detail "Applying this and all remaining tweaks without asking." }
            elseif ($r -in 'q', 'quit') { Write-Warn "Quitting at your request."; Show-Summary; exit 0 }
            else                        { Write-Host "   Please answer y, n, a or q." -ForegroundColor Red }
        }
        if ($choice -eq 'n') {
            Write-Warn "Skipped: $Name"
            $script:Stats.Skipped++
            return
        }
    }

    try {
        Write-Detail "Applying: $Name"
        & $Action
        Write-Ok "Done: $Name"
        $script:Stats.Applied++
    }
    catch {
        Write-Err "Failed: $Name -> $($_.Exception.Message)"
        $script:Stats.Failed++
    }
}

# ----------------------------------------------------------------------------
#  Start
# ----------------------------------------------------------------------------
Clear-Host
Show-Banner

# Must be elevated
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Err "This script must be run as Administrator. Right-click PowerShell > Run as administrator."
    exit 1
}
Write-Ok "Running with administrator rights."

$stamp   = Get-Date -Format 'yyyyMMdd-HHmmss'
$desktop = [Environment]::GetFolderPath('Desktop')

# Log everything to a file as well
try {
    Start-Transcript -Path (Join-Path $desktop "True-Defaults-$stamp.log") | Out-Null
    $script:Transcribing = $true
    Write-Detail "Logging to $desktop\True-Defaults-$stamp.log"
} catch {
    Write-Warn "Could not start transcript logging: $($_.Exception.Message)"
}

Write-Host ""
Write-Host "  You will be asked before every single tweak. Default answer is NO." -ForegroundColor White
Write-Host "  Nothing happens until you type y (or a)." -ForegroundColor White

# ----------------------------------------------------------------------------
#  Safety net
# ----------------------------------------------------------------------------
Write-Section "Safety net"

Invoke-Tweak -Name "Create a System Restore point" `
    -Description "Creates a restore point so you can roll back from Windows recovery." `
    -Warning "Fails if System Protection is off, or if another restore point was made in the last 24h." `
    -Action {
        Checkpoint-Computer -Description "True Defaults $stamp" -RestorePointType MODIFY_SETTINGS
        Write-Detail "Restore point created."
    }

Invoke-Tweak -Name "Back up registry keys and current settings" `
    -Description "Exports every registry key this script can touch (.reg files), plus the active power plan and service startup types, to a folder on your Desktop." `
    -Action {
        $script:BackupDir = Join-Path $desktop "True-Defaults-Backup-$stamp"
        New-Item -ItemType Directory -Force -Path $script:BackupDir | Out-Null
        Write-Detail "Backup folder: $($script:BackupDir)"

        $keys = @(
            'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection',
            'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Policies\DataCollection',
            'HKLM\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo',
            'HKCU\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo',
            'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Search',
            'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent',
            'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint',
            'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsAI',
            'HKCU\SOFTWARE\Microsoft\Siuf\Rules',
            'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile',
            'HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl',
            'HKLM\SYSTEM\CurrentControlSet\Control\Power',
            'HKCU\Control Panel\Desktop',
            'HKCU\Control Panel\Mouse',
            'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer'
        )

        # Native reg.exe writes to stderr when a key does not exist; don't let that abort us.
        $ErrorActionPreference = 'Continue'
        foreach ($k in $keys) {
            $file = Join-Path $script:BackupDir (($k -replace '[\\ ]', '_') + '.reg')
            $null = & reg.exe export $k $file /y 2>&1
            if ($LASTEXITCODE -eq 0) { Write-Detail "Exported: $k" }
            else                     { Write-Detail "Key does not exist yet (nothing to back up): $k" }
        }

        $info = Join-Path $script:BackupDir 'settings-before.txt'
        "Active power scheme:" | Out-File $info
        (& powercfg.exe /getactivescheme) | Out-File $info -Append
        "" | Out-File $info -Append
        "Services (before):" | Out-File $info -Append
        Get-Service -Name DiagTrack, dmwappushservice -ErrorAction SilentlyContinue |
            Select-Object Name, Status, StartType | Format-Table -AutoSize | Out-String | Out-File $info -Append
        Write-Detail "Saved power plan + service state to settings-before.txt"
    }

# ----------------------------------------------------------------------------
#  Privacy / telemetry
# ----------------------------------------------------------------------------
Write-Section "Privacy and telemetry"

Invoke-Tweak -Name "Set telemetry policy to 0" `
    -Description "Sets AllowTelemetry=0 in the DataCollection policy (64-bit and 32-bit views)." `
    -Warning "Windows Home/Pro treat 0 as 'Required/Basic'; only Enterprise/Education/Server honour a true 0." `
    -Action {
        Set-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' -Value 0
        Set-RegValue -Path 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Policies\DataCollection' -Name 'AllowTelemetry' -Value 0
    }

Invoke-Tweak -Name "Disable telemetry services (DiagTrack, dmwappushservice)" `
    -Description "Stops 'Connected User Experiences and Telemetry' and the WAP Push service and sets them to Disabled." `
    -Action {
        foreach ($svc in 'DiagTrack', 'dmwappushservice') {
            $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
            if (-not $s) { Write-Detail "Service not found: $svc"; continue }
            Write-Detail "$svc was: $($s.Status) / $($s.StartType)"
            if ($s.Status -ne 'Stopped') { Stop-Service -Name $svc -Force; Write-Detail "Stopped $svc" }
            Set-Service -Name $svc -StartupType Disabled
            Write-Detail "Startup type of $svc is now Disabled"
        }
    }

Invoke-Tweak -Name "Disable telemetry scheduled tasks" `
    -Description "Disables Compatibility Appraiser, CEIP, disk diagnostics, SQM, Office telemetry and similar tasks (missing ones are skipped)." `
    -Action {
        $tasks = "Microsoft Compatibility Appraiser", "KernelCeipTask",
                 "Microsoft-Windows-DiskDiagnosticDataCollector", "Proxy", "Consolidator",
                 "AitAgent", "BthSQM", "CreateObjectTask", "WinSAT", "GatherNetworkInfo",
                 "FamilySafetyMonitor", "FamilySafetyRefresh", "SQM data sender",
                 "OfficeTelemetryAgentFallBack", "OfficeTelemetryAgentLogOn"
        foreach ($name in $tasks) {
            $found = Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue
            if (-not $found) { Write-Detail "Task not found: $name"; continue }
            foreach ($t in $found) {
                try {
                    Disable-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath | Out-Null
                    Write-Detail "Disabled: $($t.TaskPath)$($t.TaskName)"
                } catch {
                    Write-Warn "Could not disable $($t.TaskPath)$($t.TaskName): $($_.Exception.Message)"
                }
            }
        }
    }

Invoke-Tweak -Name "Disable Advertising ID" `
    -Description "Turns off the per-user advertising ID and sets the matching policy." `
    -Action {
        Set-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled' -Value 0
        Set-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' -Name 'DisabledByGroupPolicy' -Value 1
    }

Invoke-Tweak -Name "Disable Cortana (policy)" `
    -Description "Sets AllowCortana=0 in the Windows Search policy." `
    -Action {
        Set-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowCortana' -Value 0
    }

Invoke-Tweak -Name "Disable Windows consumer features" `
    -Description "Stops Windows from silently installing suggested apps and promos." `
    -Warning "Only honoured on Enterprise/Education editions." `
    -Action {
        Set-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableWindowsConsumerFeatures' -Value 1
    }

Invoke-Tweak -Name "Disable feedback prompts" `
    -Description "Sets the feedback frequency to 0 (never ask) for the current user." `
    -Action {
        $p = 'HKCU:\SOFTWARE\Microsoft\Siuf\Rules'
        Set-RegValue    -Path $p -Name 'NumberOfSIUFInPeriod' -Value 0
        Remove-RegValue -Path $p -Name 'PeriodInNanoSeconds'
    }

# ----------------------------------------------------------------------------
#  Debloat
# ----------------------------------------------------------------------------
Write-Section "Remove built-in apps (asked one by one)"
Write-Detail "These are Store (Appx) apps, removed for all users and from the provisioning list."

$apps = [ordered]@{
    'Microsoft.549981C3F5F10'          = 'Cortana app'
    'Microsoft.MicrosoftOfficeHub'     = 'Office hub / "Get Office"'
    'Microsoft.Getstarted'             = 'Tips / Get Started'
    'Microsoft.WindowsMaps'            = 'Windows Maps'
    'Microsoft.MicrosoftSolitaireCollection' = 'Solitaire Collection'
    'Microsoft.BingFinance'            = 'Bing Finance'
    'Microsoft.BingNews'               = 'Bing News'
    'Microsoft.Print3D'                = 'Print 3D'
    'Microsoft.YourPhone'              = 'Phone Link / Your Phone'
    'Microsoft.WindowsFeedbackHub'     = 'Feedback Hub'
    'Microsoft.GetHelp'                = 'Get Help'
    'Microsoft.People'                 = 'People'
}

foreach ($id in $apps.Keys) {
    $friendly = $apps[$id]
    Invoke-Tweak -Name "Remove app: $friendly" `
        -Description "Package name: $id" `
        -Action {
            $installed = Get-AppxPackage -AllUsers -Name $id -ErrorAction SilentlyContinue
            if ($installed) {
                foreach ($pkg in $installed) {
                    Write-Detail "Removing installed package: $($pkg.PackageFullName)"
                    Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers
                }
            } else {
                Write-Detail "Not installed for any user: $id"
            }
            $prov = Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -eq $id }
            if ($prov) {
                foreach ($p in $prov) {
                    Write-Detail "Removing provisioned package: $($p.PackageName)"
                    Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName | Out-Null
                }
            } else {
                Write-Detail "Not in the provisioning list: $id"
            }
        }
}

Invoke-Tweak -Name "Remove Windows Media Player (legacy)" `
    -Description "Removes the optional feature / capability. This is NOT the new Media Player app." `
    -Action {
        $removed = $false
        $cap = Get-WindowsCapability -Online -Name 'Media.WindowsMediaPlayer*' -ErrorAction SilentlyContinue |
               Where-Object { $_.State -eq 'Installed' }
        foreach ($c in $cap) {
            Write-Detail "Removing capability: $($c.Name)"
            Remove-WindowsCapability -Online -Name $c.Name | Out-Null
            $removed = $true
        }
        $feat = Get-WindowsOptionalFeature -Online -FeatureName 'WindowsMediaPlayer' -ErrorAction SilentlyContinue
        if ($feat -and $feat.State -eq 'Enabled') {
            Write-Detail "Disabling optional feature: WindowsMediaPlayer"
            Disable-WindowsOptionalFeature -Online -FeatureName 'WindowsMediaPlayer' -NoRestart | Out-Null
            $removed = $true
        }
        if (-not $removed) { Write-Detail "Windows Media Player is not installed." }
    }

# ----------------------------------------------------------------------------
#  Windows AI features
# ----------------------------------------------------------------------------
Write-Section "Windows AI features (Recall and Paint)"

Invoke-Tweak -Name "Remove Windows Recall" `
    -Description "Disables the Recall optional feature and removes its payload (Disable-WindowsOptionalFeature -Remove)." `
    -Warning "Recall only exists on Windows 11 24H2 and later (mainly Copilot+ PCs). Elsewhere nothing happens. A restart may be needed." `
    -Action {
        $f = Get-WindowsOptionalFeature -Online -FeatureName 'Recall' -ErrorAction SilentlyContinue
        if (-not $f) {
            Write-Detail "Recall feature not present on this system, nothing to remove."
        }
        else {
            Write-Detail "Recall state before: $($f.State)"
            if ($f.State -in 'Enabled', 'Disabled') {
                Disable-WindowsOptionalFeature -Online -FeatureName 'Recall' -Remove -NoRestart | Out-Null
                Write-Detail "Recall disabled and payload removed."
            } else {
                Write-Detail "Recall is already disabled with its payload removed."
            }
        }
    }

Invoke-Tweak -Name "Recall: turn off saving snapshots (policy)" `
    -Description "Sets DisableAIDataAnalysis=1 (gpedit: Windows Components > Windows AI > 'Turn off saving snapshots for use with Recall' = Enabled)." `
    -Warning "Useful as a second layer if the Recall feature itself can't be removed on your build." `
    -Action {
        Set-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' -Name 'DisableAIDataAnalysis' -Value 1
    }

# Paint AI policies. In gpedit these show up under
# Computer Configuration > Administrative Templates > Windows Components > Paint
# as "Disable ..." policies, so a registry value of 1 displays as "Enabled" there
# (= the AI feature is switched OFF).
$paintPolicy = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Paint'

Invoke-Tweak -Name "Paint: disable Generative Fill" `
    -Description "Sets DisableGenerativeFill=1 (gpedit: 'Disable generative fill' = Enabled)." `
    -Warning "This covers Generative Fill only. Microsoft has no policy for Generative Erase or background removal." `
    -Action { Set-RegValue -Path $paintPolicy -Name 'DisableGenerativeFill' -Value 1 }

Invoke-Tweak -Name "Paint: disable Cocreator" `
    -Description "Sets DisableCocreator=1 (gpedit: 'Disable Cocreator' = Enabled)." `
    -Action { Set-RegValue -Path $paintPolicy -Name 'DisableCocreator' -Value 1 }

Invoke-Tweak -Name "Paint: disable Image Creator" `
    -Description "Sets DisableImageCreator=1 (gpedit: 'Disable Image Creator' = Enabled)." `
    -Action { Set-RegValue -Path $paintPolicy -Name 'DisableImageCreator' -Value 1 }

# ----------------------------------------------------------------------------
#  Performance / responsiveness
# ----------------------------------------------------------------------------
Write-Section "Performance and responsiveness"

$sysProfile = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'

Invoke-Tweak -Name "SystemResponsiveness = 10" `
    -Description "Reserves 10% of CPU for background multimedia tasks instead of the default 20%." `
    -Action { Set-RegValue -Path $sysProfile -Name 'SystemResponsiveness' -Value 10 }

Invoke-Tweak -Name "Win32PrioritySeparation = 0x26" `
    -Description "Short, fixed quanta with a foreground boost (favours the active window)." `
    -Action { Set-RegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Value 0x26 }

Invoke-Tweak -Name "Disable network throttling" `
    -Description "Sets NetworkThrottlingIndex to 0xFFFFFFFF (-1), removing the multimedia network throttle." `
    -Action { Set-RegValue -Path $sysProfile -Name 'NetworkThrottlingIndex' -Value ([int]-1) }

Invoke-Tweak -Name "Turn off Power Throttling" `
    -Description "Stops Windows from throttling background apps to save power." `
    -Warning "On laptops this can reduce battery life." `
    -Action { Set-RegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff' -Value 1 }

Invoke-Tweak -Name "Raise 'Games' multimedia task priority" `
    -Description "GPU Priority 8, Priority 6, Scheduling Category High, SFIO Priority High." `
    -Action {
        $p = "$sysProfile\Tasks\Games"
        Set-RegValue -Path $p -Name 'GPU Priority'        -Value 8
        Set-RegValue -Path $p -Name 'Priority'            -Value 6
        Set-RegValue -Path $p -Name 'Scheduling Category' -Value 'High' -Type String
        Set-RegValue -Path $p -Name 'SFIO Priority'       -Value 'High' -Type String
    }

Invoke-Tweak -Name "Faster menu animations (MenuShowDelay = 100 ms)" `
    -Description "Menus open after 100 ms instead of the default 400 ms." `
    -Action { Set-RegValue -Path 'HKCU:\Control Panel\Desktop' -Name 'MenuShowDelay' -Value '100' -Type String }

Invoke-Tweak -Name "Remove startup app delay" `
    -Description "Sets StartupDelayInMSec=0 so startup apps launch immediately after login." `
    -Action { Set-RegValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize' -Name 'StartupDelayInMSec' -Value 0 }

Invoke-Tweak -Name "Activate the High Performance power plan" `
    -Description "Switches the active power plan to High Performance (creates it if missing)." `
    -Warning "Higher power use and heat; not recommended on battery-powered laptops." `
    -Action {
        $guid = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
        if (-not ((powercfg.exe /list) -match $guid)) {
            Write-Detail "High Performance plan not listed; creating it."
            powercfg.exe -duplicatescheme $guid | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "powercfg could not create the High Performance plan." }
        }
        powercfg.exe -setactive $guid
        if ($LASTEXITCODE -ne 0) { throw "powercfg could not activate the plan (exit code $LASTEXITCODE)." }
        Write-Detail "Active plan: $((powercfg.exe /getactivescheme) -join ' ')"
    }

Invoke-Tweak -Name "Disable hibernation" `
    -Description "Turns hibernation off and deletes hiberfil.sys (frees several GB)." `
    -Warning "This also disables Fast Startup." `
    -Action {
        powercfg.exe /hibernate off
        if ($LASTEXITCODE -ne 0) { throw "powercfg /hibernate off failed (exit code $LASTEXITCODE)." }
    }

Invoke-Tweak -Name "Disable mouse acceleration (Enhance pointer precision)" `
    -Description "Sets MouseSpeed/Threshold1/Threshold2 to 0 and applies it to the current session right away." `
    -Action {
        $p = 'HKCU:\Control Panel\Mouse'
        Set-RegValue -Path $p -Name 'MouseSpeed'      -Value '0' -Type String
        Set-RegValue -Path $p -Name 'MouseThreshold1' -Value '0' -Type String
        Set-RegValue -Path $p -Name 'MouseThreshold2' -Value '0' -Type String

        if (-not ('TrueDefaults.Native' -as [type])) {
            Add-Type -Namespace TrueDefaults -Name Native -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true)]
public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, int[] pvParam, uint fWinIni);
'@
        }
        # SPI_SETMOUSE = 0x0004, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE = 3
        if ([TrueDefaults.Native]::SystemParametersInfo(0x0004, 0, [int[]](0, 0, 0), 3)) {
            Write-Detail "Applied to the running session."
        } else {
            Write-Warn "Saved to the registry, but live apply failed; sign out and back in."
        }
    }

# ----------------------------------------------------------------------------
Show-Summary
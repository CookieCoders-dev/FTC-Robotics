<#
Fix-Xbox-DriverHub.ps1

Adds a device-specific Android key layout for a wired Microsoft Xbox Series
controller (VID 045E, PID 0B12) to a REV Driver Hub. It does not flash, reset,
or modify the Control Hub. The Driver Hub must be a debug-enabled build that
permits "adb root". The original, built-in Xbox One key layout is copied; the
script checks its axis declarations before use.

Windows setup:
1. Install Android SDK Platform Tools from
   https://developer.android.com/tools/releases/platform-tools.
2. Power on the Driver Hub, connect its USB-C port to the PC with a data
   cable, enable USB debugging if needed, and approve any authorization prompt.
   Keep the robot disabled. Connect the controller to the Driver Hub's USB-A.
3. In PowerShell, run (replace the paths as needed):
   & "C:\path\Fix-Xbox-DriverHub.ps1" -AdbPath "C:\path\platform-tools\adb.exe"
   If adb is on PATH, omit -AdbPath.
4. Follow the prompts. ADB root may briefly disconnect USB; reconnect the
   Driver Hub if instructed. The script reboots the Driver Hub, not the robot.
5. In the Driver Station remove any conflicting Gamepad Type Override.
   Bind with Start+A and use Utility Modes > Test Gamepad to verify both sticks,
   triggers, and buttons separately before driving.

The file is on the Driver Hub's data partition and can be removed by a factory
reset or reflash. Android/REV updates may alter or remove it. This is an
unsupported customization; check current FIRST competition rules with officials.
Rebooting also returns ADB to normal non-root mode on the observed hub.

To undo, use Remove Mapping in the GUI. It only removes a mapping that matches
the built-in Xbox layout, then reboots the Driver Hub.
#>

[CmdletBinding()]
param(
    [string]$AdbPath = "adb",
    [string]$Serial,
    [switch]$Remove
)

$ErrorActionPreference = "Stop"
$source = "/system/usr/keylayout/Vendor_045e_Product_02ea.kl"
$target = "/data/system/devices/keylayout/Vendor_045e_Product_0b12.kl"
$rootRequested = $false

function Invoke-Adb {
    param([string[]]$Arguments)
    $result = & $AdbPath @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "ADB failed ($LASTEXITCODE): $($Arguments -join ' ')`n$($result -join "`n")"
    }
    return ($result -join "`n").Trim()
}

function Wait-ForHub {
    param([int]$Seconds = 25)
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        $devices = @(& $AdbPath devices 2>&1)
        if ($LASTEXITCODE -eq 0 -and
            ($devices -match ("^" + [regex]::Escape($Serial) + "\s+device\s*$"))) {
            return $true
        }
        Start-Sleep -Seconds 2
    }
    return $false
}

function Remove-MatchingMapping {
    $removeScript = @'
set -e
src=/system/usr/keylayout/Vendor_045e_Product_02ea.kl
dest=/data/system/devices/keylayout/Vendor_045e_Product_0b12.kl
if [ -L "$dest" ]; then
  echo "Target is a symbolic link; refusing to remove it." >&2
  exit 1
elif [ ! -e "$dest" ]; then
  echo "No mapping exists at the target path."
elif [ ! -f "$dest" ]; then
  echo "Target is not a regular file; refusing to remove it." >&2
  exit 1
elif ! cmp -s "$src" "$dest"; then
  echo "Mapping differs or cannot be compared; refusing to remove it." >&2
  exit 1
else
  rm "$dest"
  if [ -e "$dest" ] || [ -L "$dest" ]; then
    echo "Mapping removal verification failed." >&2
    exit 1
  fi
  echo "Matching Xbox mapping removed."
fi
'@
    return Invoke-Adb @("-s", $Serial, "shell", $removeScript)
}

try {
    $deviceList = Invoke-Adb @("devices")
    $connected = @($deviceList -split "`n" | Where-Object { $_ -match '^\S+\s+device\s*$' } |
        ForEach-Object { ($_ -split '\s+')[0] })
    if (-not $Serial) {
        $hubs = @()
        foreach ($candidate in $connected) {
            $model = & $AdbPath -s $candidate shell getprop ro.product.model 2>$null
            if ($LASTEXITCODE -eq 0 -and "$model".Trim() -eq "Driver Hub") {
                $hubs += $candidate
            }
        }
        if ($hubs.Count -ne 1) {
            throw "Expected one connected REV Driver Hub; found $($hubs.Count). Connect one or specify -Serial."
        }
        $Serial = $hubs[0]
    }
    if ($Serial -notin $connected) {
        throw "Selected device '$Serial' is not connected and authorized in adb."
    }
    $model = Invoke-Adb @("-s", $Serial, "shell", "getprop", "ro.product.model")
    if ($model -ne "Driver Hub") {
        throw "Selected device is '$model', not a REV Driver Hub. Stopping."
    }
    $debuggable = Invoke-Adb @("-s", $Serial, "shell", "getprop", "ro.debuggable")
    if ($debuggable -ne "1") {
        throw "This Driver Hub does not report a debug-enabled OS; adb root may not work. No changes made."
    }
    $os = Invoke-Adb @("-s", $Serial, "shell", "getprop", "ro.driverhub.os.version")
    if (-not $Remove) {
        $mapping = Invoke-Adb @("-s", $Serial, "shell", "cat", $source)
        $required = @(
            '^\s*axis\s+0x00\s+X(\s|$)',
            '^\s*axis\s+0x01\s+Y(\s|$)',
            '^\s*axis\s+0x03\s+Z(\s|$)',
            '^\s*axis\s+0x04\s+RZ(\s|$)',
            '^\s*axis\s+0x02\s+LTRIGGER(\s|$)',
            '^\s*axis\s+0x05\s+RTRIGGER(\s|$)',
            '^\s*key\s+304\s+BUTTON_A(\s|$)',
            '^\s*key\s+305\s+BUTTON_B(\s|$)',
            '^\s*key\s+307\s+BUTTON_X(\s|$)',
            '^\s*key\s+308\s+BUTTON_Y(\s|$)',
            '^\s*key\s+315\s+BUTTON_START(\s|$)'
        )
        foreach ($pattern in $required) {
            if ($mapping -notmatch "(?m)$pattern") {
                throw "The built-in Xbox layout differs from the expected mapping. No changes made. Missing: $pattern"
            }
        }
    }

    Write-Host "Target: REV Driver Hub $Serial, OS $os"
    if ($Remove) {
        Write-Host "This removes the matching $target and reboots the Driver Hub; no factory reset."
    } else {
        Write-Host "This installs $target and reboots the Driver Hub; no factory reset."
    }
    if ((Read-Host "Type YES to continue") -cne "YES") {
        Write-Host "Cancelled; no changes made."
        return
    }

    $rootRequested = $true
    Write-Host "Restarting ADB as root. If USB disappears, reconnect the Driver Hub."
    $rootOutput = & $AdbPath -s $Serial root 2>&1
    $rootExit = $LASTEXITCODE
    Write-Host ($rootOutput -join "`n")
    if (-not (Wait-ForHub)) {
        Read-Host "Reconnect the Driver Hub USB-C cable and approve any prompt, then press Enter"
        if (-not (Wait-ForHub)) {
            throw "Driver Hub did not reconnect. Reboot it to return ADB to non-root mode."
        }
    }
    $identity = Invoke-Adb @("-s", $Serial, "shell", "id")
    if ($identity -notmatch '^uid=0\(root\)') {
        throw "ADB root unavailable (exit $rootExit). No layout was changed."
    }
    $model = Invoke-Adb @("-s", $Serial, "shell", "getprop", "ro.product.model")
    if ($model -ne "Driver Hub") {
        throw "Device identity changed after ADB restarted; stopping."
    }

    if ($Remove) {
        Write-Host (Remove-MatchingMapping)
    } else {
        # Never overwrite a different file; noclobber protects the absent-file check.
        $install = @'
set -e
src=/system/usr/keylayout/Vendor_045e_Product_02ea.kl
dest=/data/system/devices/keylayout/Vendor_045e_Product_0b12.kl
if [ -e "$dest" ]; then
  cmp -s "$src" "$dest" || { echo "A different mapping already exists; refusing to overwrite." >&2; exit 1; }
  echo "Existing mapping already matches."
else
  mkdir -p /data/system/devices/keylayout
  set -C
  cat "$src" > "$dest"
  chmod 644 "$dest"
  restorecon /data/system/devices /data/system/devices/keylayout "$dest"
  cmp -s "$src" "$dest" || { echo "Installed mapping verification failed." >&2; exit 1; }
  echo "Mapping installed and matches the built-in layout."
fi
'@
        Write-Host (Invoke-Adb @("-s", $Serial, "shell", $install))
    }

    Write-Host "Rebooting the Driver Hub to reload the layout and leave root mode."
    [void](Invoke-Adb @("-s", $Serial, "reboot"))
    if (-not (Wait-ForHub -Seconds 90)) {
        throw "The Driver Hub has not reconnected yet. Wait for it to boot and reconnect USB; verify manually."
    }
    $completed = $false
    for ($i = 0; $i -lt 30; $i++) {
        $boot = & $AdbPath -s $Serial shell getprop sys.boot_completed 2>$null
        if ($LASTEXITCODE -eq 0 -and "$boot".Trim() -eq "1") {
            $completed = $true
            break
        }
        Start-Sleep -Seconds 2
    }
    if (-not $completed) {
        throw "Driver Hub boot did not complete in time. Verify the layout after it finishes booting."
    }
    $postIdentity = Invoke-Adb @("-s", $Serial, "shell", "id")
    if ($postIdentity -match '^uid=0\(root\)') {
        throw "ADB is still running as root after reboot. Stop and investigate before continuing."
    }
    $rootRequested = $false
    if ($Remove) {
        Write-Host "Removal complete. The Driver Hub has rebooted."
    } else {
        $inputState = Invoke-Adb @("-s", $Serial, "shell", "dumpsys", "input")
        if ($inputState -match [regex]::Escape($target)) {
            Write-Host "Android loaded the new controller layout after reboot."
        } else {
            Write-Warning "Layout file was installed, but Android has not shown it as loaded. Reconnect the controller and check dumpsys input."
        }
        Write-Host "Next: remove any conflicting DS Gamepad Type Override and run Test Gamepad with the robot disabled."
    }
} catch {
    if ($rootRequested) {
        Write-Warning "ADB root may still be active. Reboot the Driver Hub before leaving it connected."
    }
    [Console]::Error.WriteLine($_)
    exit 1
}

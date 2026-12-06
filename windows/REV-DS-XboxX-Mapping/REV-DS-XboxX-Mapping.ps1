[CmdletBinding()]
param()

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:adbPath = $null
$script:hubSerial = $null
$script:installerProcess = $null
$script:installer = Join-Path $PSScriptRoot 'Fix-Xbox-DriverHub.ps1'
$script:downloadUrl = 'https://developer.android.com/studio'

function Find-Adb {
    $candidates = @()
    foreach ($sdk in @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)) {
        if ($sdk) { $candidates += Join-Path $sdk 'platform-tools\adb.exe' }
    }
    if ($env:LOCALAPPDATA) {
        $candidates += Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    }
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    $command = Get-Command adb.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { return $command.Source }
    return $null
}

function Invoke-AdbCommand {
    param([string[]]$Arguments)
    $output = @(& $script:adbPath @Arguments 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw "ADB failed ($LASTEXITCODE): $($output -join "`n")"
    }
    return ($output -join "`n").Trim()
}

function Get-HubStatus {
    $devices = Invoke-AdbCommand @('devices', '-l')
    $hubs = @()
    $pending = $false
    $unknownTransport = $false
    foreach ($line in ($devices -split "`n")) {
        if ($line -notmatch '^\s*(\S+)\s+(device|unauthorized|offline)\s*(.*)$') { continue }
        $serial, $state, $details = $Matches[1], $Matches[2], $Matches[3]
        if ($details -notmatch '(^|\s)usb:\S+') {
            if ($serial -notmatch '[:]' -and $serial -notmatch '^adb-.*\._adb-tls-connect\._tcp') {
                $unknownTransport = $true
            }
            continue
        }
        if ($state -ne 'device') { $pending = $true; continue }
        $model = Invoke-AdbCommand @('-s', $serial, 'shell', 'getprop', 'ro.product.model')
        if ($model -eq 'Driver Hub') { $hubs += $serial }
    }
    if ($hubs.Count -gt 1) {
        return @{ Serial = $null; Message = 'Multiple USB Driver Hubs detected. Connect only the intended hub.' }
    }
    if ($hubs.Count -eq 1) {
        if ($hubs[0] -notmatch '^[A-Za-z0-9._-]+$') {
            return @{ Serial = $null; Message = 'The Driver Hub serial contains unsupported characters.' }
        }
        return @{ Serial = $hubs[0]; Message = "USB Driver Hub detected: $($hubs[0])" }
    }
    if ($pending) {
        return @{ Serial = $null; Message = 'USB device offline or unauthorized. Approve USB debugging on the hub.' }
    }
    if ($unknownTransport) {
        return @{ Serial = $null; Message = 'A device was found, but ADB did not report USB transport. Check the USB connection.' }
    }
    return @{ Serial = $null; Message = 'No authorized USB Driver Hub detected.' }
}

function Get-MappingStatus {
    param([string]$Serial)
    $check = @'
dir=/data/system/devices/keylayout
src=/system/usr/keylayout/Vendor_045e_Product_02ea.kl
dest="$dir/Vendor_045e_Product_0b12.kl"
if [ ! -x /data/system/devices ]; then
  echo inaccessible
elif [ ! -d "$dir" ]; then
  echo absent
elif [ ! -x "$dir" ]; then
  echo inaccessible
elif [ ! -e "$dest" ]; then
  echo absent
elif [ ! -r "$dest" ] || [ ! -r "$src" ]; then
  echo inaccessible
elif cmp -s "$src" "$dest"; then
  echo matches
else
  echo different
fi
'@
    $result = Invoke-AdbCommand @('-s', $Serial, 'shell', $check)
    switch ($result) {
        'matches' { return 'Installed: mapping matches the built-in layout.' }
        'absent' { return 'Not installed: mapping file was not found.' }
        'different' { return 'A mapping exists but differs, or could not be compared. It will not be overwritten.' }
        'inaccessible' { return 'Unknown: ADB cannot read the mapping location without additional access.' }
        default { throw "Unexpected mapping check response: $result" }
    }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = 'REV-DS-XboxX-Mapping'
$form.ClientSize = New-Object System.Drawing.Size(760, 660)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'
$form.MaximizeBox = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(242, 246, 251)
$form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

$header = New-Object System.Windows.Forms.Panel
$header.SetBounds(0, 0, 760, 69)
$header.BackColor = [System.Drawing.Color]::FromArgb(29, 55, 89)
$form.Controls.Add($header)
$title = New-Object System.Windows.Forms.Label
$title.Text = 'Xbox Series X/S Controller Setup'
$title.ForeColor = [System.Drawing.Color]::White
$title.Font = New-Object System.Drawing.Font('Segoe UI', 16, [System.Drawing.FontStyle]::Bold)
$title.SetBounds(20, 7, 700, 32)
$header.Controls.Add($title)
$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = 'REV Driver Hub  |  Ask a mentor for help if you get stuck'
$subtitle.ForeColor = [System.Drawing.Color]::FromArgb(211, 227, 246)
$subtitle.SetBounds(23, 41, 390, 23)
$header.Controls.Add($subtitle)
$riskLabel = New-Object System.Windows.Forms.Label
$riskLabel.Text = 'Unofficial and unsupported--use at your own risk.'
$riskLabel.ForeColor = [System.Drawing.Color]::White
$riskLabel.TextAlign = [System.Drawing.ContentAlignment]::MiddleRight
$riskLabel.SetBounds(405, 41, 335, 23)
$header.Controls.Add($riskLabel)

$guideTitle = New-Object System.Windows.Forms.Label
$guideTitle.Text = '1. Get Ready (Scroll for All the Steps)'
$guideTitle.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$guideTitle.SetBounds(20, 82, 700, 26)
$form.Controls.Add($guideTitle)
$guide = New-Object System.Windows.Forms.RichTextBox
$guide.Multiline = $true
$guide.ReadOnly = $true
$guide.ScrollBars = 'Vertical'
$guide.BackColor = [System.Drawing.Color]::White
$guide.SetBounds(20, 112, 720, 245)
$guideText = @'
Keep the robot disabled. Ask a mentor to help.

1. Turn on the Driver Hub (the Driver Station). Use a USB data cable to connect the USB-C port on the Driver Hub to this computer. Plug the Xbox Series X/S controller into a USB-A port on the Driver Hub.

2. On the Driver Hub, open the Android **Settings** app. Find **Developer options** (often under **System**). If you cannot see it, open **About device** or **About phone**, find **Build number**, and tap it 7 times. Go back and open **Developer options**. The names and locations can vary by version.

3. Turn on **Developer options** if needed, then turn on **USB debugging**. If the Driver Hub asks to allow **USB debugging** for this computer, tap **Allow**. Only approve a computer you trust.

4. Below, click **Refresh**. If ADB is missing, click **Locate ADB** or **Get Android Studio** and ask a mentor for help. In Android Studio, use **SDK Manager** to install Android SDK Platform Tools.

5. When the Driver Hub is detected, click **Copy Mapping**. A window opens: read the instructions, type YES when asked, and press Enter. The Driver Hub will reboot. Follow any reconnect prompts and wait for it to finish.

To undo this change later, connect the Driver Hub again and click **Remove Mapping**. It removes only a matching layout and reboots the Driver Hub. Ask a mentor for help if the layout differs.

6. With the robot still disabled, remove any conflicting **Gamepad Type Override** in Driver Station, bind with Start + A, and check sticks, triggers, and buttons in **Utility Modes** > **Test Gamepad**. Menu names may vary by version.

7. When finished, on the Driver Hub open **Settings** > **Developer options** (possibly under **System**) and turn OFF **USB debugging**. The tool does not turn it off for you.

This is an unsupported change. Ask a mentor to check current FIRST competition rules with officials. The hub must have a debug-enabled OS that allows ADB root.
'@
$unsupportedWarning = 'This is an unsupported change.'
$guideBoldFont = New-Object System.Drawing.Font($guide.Font, [System.Drawing.FontStyle]::Bold)
$offset = 0
$guideStyles = [System.Collections.Generic.List[object]]::new()
foreach ($match in [regex]::Matches($guideText, '\*\*(.+?)\*\*|(This is an unsupported change\.)')) {
    $guide.AppendText($guideText.Substring($offset, $match.Index - $offset))
    if ($match.Groups[1].Success) {
        $guide.AppendText($match.Groups[1].Value)
        $guideStyles.Add(@{ Start = $guide.TextLength - $match.Groups[1].Length; Length = $match.Groups[1].Length; Warning = $false })
    } else {
        $guide.AppendText($match.Groups[2].Value)
        $guideStyles.Add(@{ Start = $guide.TextLength - $match.Groups[2].Length; Length = $match.Groups[2].Length; Warning = $true })
    }
    $offset = $match.Index + $match.Length
}
$guide.AppendText($guideText.Substring($offset))
$guide.Select(0, 0)
$guide.ScrollToCaret()
$form.Controls.Add($guide)
$form.Add_FormClosed({ $guideBoldFont.Dispose() })

$statusTitle = New-Object System.Windows.Forms.Label
$statusTitle.Text = '2. Check Your Connection'
$statusTitle.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$statusTitle.SetBounds(20, 370, 700, 26)
$form.Controls.Add($statusTitle)

$adbLabel = New-Object System.Windows.Forms.Label
$adbLabel.SetBounds(25, 405, 710, 38)
$form.Controls.Add($adbLabel)
$hubLabel = New-Object System.Windows.Forms.Label
$hubLabel.SetBounds(25, 450, 710, 38)
$form.Controls.Add($hubLabel)
$mappingLabel = New-Object System.Windows.Forms.Label
$mappingLabel.SetBounds(25, 495, 710, 48)
$form.Controls.Add($mappingLabel)

$notice = New-Object System.Windows.Forms.Label
$notice.SetBounds(20, 553, 720, 28)
$notice.Text = '3. Choose Copy Mapping or Remove Mapping and follow the new window.'
$notice.Font = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($notice)

$refresh = New-Object System.Windows.Forms.Button
$refresh.Text = 'Refresh'
$refresh.SetBounds(20, 590, 95, 40)
$form.Controls.Add($refresh)
$browse = New-Object System.Windows.Forms.Button
$browse.Text = 'Locate ADB...'
$browse.SetBounds(125, 590, 110, 40)
$form.Controls.Add($browse)
$install = New-Object System.Windows.Forms.Button
$install.Text = 'Copy Mapping...'
$install.SetBounds(245, 590, 125, 40)
$install.BackColor = [System.Drawing.Color]::FromArgb(28, 102, 171)
$install.ForeColor = [System.Drawing.Color]::White
$install.FlatStyle = 'Flat'
$form.Controls.Add($install)
$remove = New-Object System.Windows.Forms.Button
$remove.Text = 'Remove Mapping...'
$remove.SetBounds(380, 590, 150, 40)
$form.Controls.Add($remove)
$studio = New-Object System.Windows.Forms.Button
$studio.Text = 'Get Android Studio...'
$studio.SetBounds(540, 590, 190, 40)
$form.Controls.Add($studio)
$form.ActiveControl = $refresh

function Select-Adb {
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    try {
        $dialog.Title = 'Locate adb.exe from Android SDK Platform Tools'
        $dialog.Filter = 'ADB executable (adb.exe)|adb.exe'
        $dialog.CheckFileExists = $true
        if ($dialog.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
            $script:adbPath = $dialog.FileName
        }
    } finally { $dialog.Dispose() }
}

function Refresh-Status {
    $script:hubSerial = $null
    $install.Enabled = $false
    $remove.Enabled = $false
    $hubLabel.Text = 'Driver Hub: not checked.'
    $mappingLabel.Text = 'Mapping: not checked.'
    if (-not $script:adbPath) { $script:adbPath = Find-Adb }
    if (-not $script:adbPath) {
        $adbLabel.Text = 'ADB: not found. Locate adb.exe or install Android SDK Platform Tools.'
        return
    }
    $adbLabel.Text = "ADB: checking $script:adbPath"
    try {
        $version = Invoke-AdbCommand @('version')
        if ($version -notmatch 'Android Debug Bridge') { throw 'The selected executable did not identify itself as ADB.' }
        $adbLabel.Text = "ADB: available at $script:adbPath"
        $hub = Get-HubStatus
        $hubLabel.Text = "Driver Hub: $($hub.Message)"
        if ($hub.Serial) {
            $script:hubSerial = $hub.Serial
            $mappingLabel.Text = "Mapping: $(Get-MappingStatus $hub.Serial)"
            if (-not (Test-Path -LiteralPath $script:installer -PathType Leaf)) {
                $mappingLabel.Text += ' Installer script is missing.'
            } elseif ($script:installerProcess -and -not $script:installerProcess.HasExited) {
                $mappingLabel.Text += ' Close the installer window before starting it again.'
            } else {
                $install.Enabled = $true
                $remove.Enabled = $true
            }
        }
    } catch {
        $mappingLabel.Text = "Status check failed: $($_.Exception.Message)"
    }
}

$refresh.Add_Click({ Refresh-Status })
$browse.Add_Click({ Select-Adb; Refresh-Status })
function Start-MappingOperation {
    param([switch]$Remove)
    if (-not $script:hubSerial) { return }
    $action = if ($Remove) { 'Remove Mapping' } else { 'Copy Mapping' }
    $description = if ($Remove) { 'remove the matching Xbox mapping' } else { 'copy the Xbox mapping' }
    $answer = [System.Windows.Forms.MessageBox]::Show(
        $form, "This opens a PowerShell window to $description on Driver Hub $script:hubSerial. It checks the device and asks for confirmation, then reboots the Driver Hub. Keep the robot disabled. Continue?",
        $action, 'YesNo', 'Warning')
    if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    try {
        $arguments = @('-NoExit', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f $script:installer),
            '-AdbPath', ('"{0}"' -f $script:adbPath), '-Serial', $script:hubSerial)
        if ($Remove) { $arguments += '-Remove' }
        $script:installerProcess = Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments -PassThru -ErrorAction Stop
        $install.Enabled = $false
        $script:remove.Enabled = $false
        $mappingLabel.Text = 'Mapping: operation opened. Follow its prompts, then click Refresh.'
    } catch {
        [void][System.Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Unable to start operation', 'OK', 'Error')
    }
}
$install.Add_Click({ Start-MappingOperation })
$remove.Add_Click({ Start-MappingOperation -Remove })
$studio.Add_Click({
    $winget = Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $available = $false
    if ($winget) {
        try {
            $output = @(& $winget.Source show --id Google.AndroidStudio --exact --source winget --accept-source-agreements 2>&1)
            $available = $LASTEXITCODE -eq 0
        } catch { $output = @($_.Exception.Message) }
    }
    if ($available) {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            $form, 'Install Android Studio using winget? This is a large download. Follow any prompts in the terminal.',
            'Install Android Studio', 'YesNo', 'Question')
        if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
            try {
                Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoExit', '-Command',
                    '"& winget.exe install --id Google.AndroidStudio --exact --source winget"') -ErrorAction Stop
            } catch {
                [void][System.Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Unable to start winget', 'OK', 'Error')
            }
        }
    } else {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            $form, 'Android Studio could not be found in winget. Open the official Android Studio download page?',
            'Android Studio', 'YesNo', 'Question')
        if ($answer -eq [System.Windows.Forms.DialogResult]::Yes) {
            try { Start-Process $script:downloadUrl -ErrorAction Stop }
            catch { [void][System.Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Unable to open browser', 'OK', 'Error') }
        }
    }
})
$form.Add_Shown({
    foreach ($style in $guideStyles) {
        $guide.Select($style.Start, $style.Length)
        $guide.SelectionFont = $guideBoldFont
        if ($style.Warning) { $guide.SelectionColor = [System.Drawing.Color]::Firebrick }
    }
    $guide.Select(0, 0)
    $guide.SelectionColor = $guide.ForeColor
    $guide.SelectionFont = $guide.Font
    Refresh-Status
    if (-not $script:adbPath) { Select-Adb; Refresh-Status }
})
[void]$form.ShowDialog()

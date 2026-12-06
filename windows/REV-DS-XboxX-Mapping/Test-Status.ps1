$ErrorActionPreference = 'Stop'
$path = Join-Path $PSScriptRoot 'REV-DS-XboxX-Mapping.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
foreach ($name in @('Find-Adb', 'Get-HubStatus', 'Get-MappingStatus')) {
    $definition = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name
    }, $true)
    if (-not $definition) { throw "Missing function $name" }
    Invoke-Expression $definition.Extent.Text
}

$script:devices = ''
$script:models = @{}
$script:mapping = ''
function Invoke-AdbCommand {
    param([string[]]$Arguments)
    if ($Arguments[0] -eq 'devices') { return $script:devices }
    if ($Arguments[2] -eq 'shell' -and $Arguments[3] -eq 'getprop') {
        return $script:models[$Arguments[1]]
    }
    if ($Arguments[2] -eq 'shell') { return $script:mapping }
    throw "Unexpected ADB arguments: $Arguments"
}
function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

$tempRoot = Join-Path $env:TEMP ('rev-mapping-test-' + [guid]::NewGuid().ToString())
$savedEnv = @{}
foreach ($name in @('ANDROID_HOME', 'ANDROID_SDK_ROOT', 'LOCALAPPDATA', 'PATH')) {
    $savedEnv[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
try {
    $sdk = Join-Path $tempRoot 'sdk'
    $local = Join-Path $tempRoot 'local'
    $pathDir = Join-Path $tempRoot 'path'
    $sdkTools = Join-Path $sdk 'platform-tools'
    $defaultTools = Join-Path $local 'Android\Sdk\platform-tools'
    foreach ($directory in @($sdkTools, $defaultTools, $pathDir)) {
        [void](New-Item -ItemType Directory -Path $directory -Force)
        [void](New-Item -ItemType File -Path (Join-Path $directory 'adb.exe'))
    }
    $env:ANDROID_HOME = $sdk
    $env:ANDROID_SDK_ROOT = ''
    $env:LOCALAPPDATA = $local
    $env:PATH = $pathDir
    Assert-True ((Find-Adb) -eq (Join-Path $sdkTools 'adb.exe')) 'Configured SDK ADB should be found.'
    $env:ANDROID_HOME = ''
    Assert-True ((Find-Adb) -eq (Join-Path $defaultTools 'adb.exe')) 'Default SDK ADB should be found.'
    $env:LOCALAPPDATA = ''
    Assert-True ((Find-Adb) -eq (Join-Path $pathDir 'adb.exe')) 'ADB on PATH should be found.'
    $env:PATH = ''
    Assert-True (-not (Find-Adb)) 'Missing ADB should not be reported as available.'
} finally {
    foreach ($name in $savedEnv.Keys) {
        [Environment]::SetEnvironmentVariable($name, $savedEnv[$name], 'Process')
    }
    if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
}

$script:devices = "List of devices attached`nUSB123 device usb:1-1 product:hub"
$script:models = @{ USB123 = 'Driver Hub' }
$hub = Get-HubStatus
Assert-True ($hub.Serial -eq 'USB123') 'Authorized USB Driver Hub should be detected.'

$script:devices = "List of devices attached`n192.168.1.5:5555 device product:hub"
Assert-True (-not (Get-HubStatus).Serial) 'Wireless ADB must not be reported as USB.'
$script:devices = "USB123 unauthorized usb:1-1"
Assert-True ((Get-HubStatus).Message -match 'unauthorized') 'Unauthorized USB must be reported.'
$script:devices = "USB123 device usb:1-1`nUSB456 device usb:1-2"
$script:models.USB456 = 'Driver Hub'
Assert-True ((Get-HubStatus).Message -match 'Multiple') 'Multiple hubs must not be selected.'
$script:devices = "USB123 device product:hub"
Assert-True ((Get-HubStatus).Message -match 'did not report USB') 'Unknown transport must not be called USB.'
$script:devices = "USB123 device usb:1-1"
$script:models.USB123 = 'Control Hub'
Assert-True (-not (Get-HubStatus).Serial) 'A non-Driver Hub must not be selected.'

foreach ($case in @(
    @{ Result = 'matches'; Expected = '^Installed:' },
    @{ Result = 'absent'; Expected = '^Not installed:' },
    @{ Result = 'inaccessible'; Expected = '^Unknown:' },
    @{ Result = 'different'; Expected = '^A mapping exists but differs' }
)) {
    $script:mapping = $case.Result
    Assert-True ((Get-MappingStatus 'USB123') -match $case.Expected) "Unexpected status for $($case.Result)."
}
$script:mapping = 'unexpected'
$rejected = $false
try { [void](Get-MappingStatus 'USB123') } catch { $rejected = $true }
Assert-True $rejected 'Unexpected mapping responses must be reported as errors.'

$installer = Join-Path $PSScriptRoot 'Fix-Xbox-DriverHub.ps1'
$tokens = $null
$errors = $null
$installerAst = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors | Out-String) }
$definition = $installerAst.Find({
    param($node)
    $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Remove-MatchingMapping'
}, $true)
if (-not $definition) { throw 'Missing Remove-MatchingMapping function.' }
Invoke-Expression $definition.Extent.Text
$Serial = 'USB123'
$script:removeResponse = 'Matching Xbox mapping removed.'
function Invoke-Adb {
    param([string[]]$Arguments)
    Assert-True ($Arguments[0] -eq '-s' -and $Arguments[1] -eq 'USB123' -and $Arguments[2] -eq 'shell') 'Removal must target the selected hub.'
    $script:removeShell = $Arguments[3]
    return $script:removeResponse
}
[void](Remove-MatchingMapping)
Assert-True ($script:removeShell -match 'dest=/data/system/devices/keylayout/Vendor_045e_Product_0b12\.kl') 'Removal must use the exact Xbox mapping path.'

$sh = Get-Command sh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($sh) {
    $tempRoot = Join-Path $env:TEMP ('rev-remove-test-' + [guid]::NewGuid().ToString())
    [void](New-Item -ItemType Directory -Path $tempRoot)
    try {
        $src = Join-Path $tempRoot 'source.kl'
        $dest = Join-Path $tempRoot 'target.kl'
        $shellFile = Join-Path $tempRoot 'remove.sh'
        $sourcePath = $src.Replace('\', '/')
        $destPath = $dest.Replace('\', '/')
        $shell = $script:removeShell.Replace('src=/system/usr/keylayout/Vendor_045e_Product_02ea.kl', "src='$sourcePath'").Replace('dest=/data/system/devices/keylayout/Vendor_045e_Product_0b12.kl', "dest='$destPath'")
        [System.IO.File]::WriteAllText($shellFile, $shell.Replace("`r`n", "`n"), [System.Text.Encoding]::ASCII)
        [System.IO.File]::WriteAllText($src, 'matching layout')
        [System.IO.File]::WriteAllText($dest, 'matching layout')
        $ErrorActionPreference = 'Continue'
        $output = & $sh.Source $shellFile 2>&1
        $ErrorActionPreference = 'Stop'
        Assert-True ($LASTEXITCODE -eq 0 -and -not (Test-Path -LiteralPath $dest)) 'A matching mapping should be removed.'
        $ErrorActionPreference = 'Continue'
        $output = & $sh.Source $shellFile 2>&1
        $ErrorActionPreference = 'Stop'
        Assert-True ($LASTEXITCODE -eq 0 -and "$output" -match 'No mapping') 'An absent mapping should be handled safely.'
        [System.IO.File]::WriteAllText($dest, 'different layout')
        $ErrorActionPreference = 'Continue'
        $output = & $sh.Source $shellFile 2>&1
        $ErrorActionPreference = 'Stop'
        Assert-True ($LASTEXITCODE -ne 0 -and (Get-Content -Raw -LiteralPath $dest) -eq 'different layout') 'A different mapping must be preserved.'
        Remove-Item -LiteralPath $src
        $ErrorActionPreference = 'Continue'
        $output = & $sh.Source $shellFile 2>&1
        $ErrorActionPreference = 'Stop'
        Assert-True ($LASTEXITCODE -ne 0 -and (Test-Path -LiteralPath $dest)) 'A mapping must be preserved if comparison is unavailable.'
        Remove-Item -LiteralPath $dest
        [void](New-Item -ItemType Directory -Path $dest)
        $ErrorActionPreference = 'Continue'
        $output = & $sh.Source $shellFile 2>&1
        $ErrorActionPreference = 'Stop'
        Assert-True ($LASTEXITCODE -ne 0 -and (Test-Path -LiteralPath $dest -PathType Container)) 'A non-file target must be preserved.'
    } finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force
    }
} else {
    Write-Warning 'Shell-based removal checks skipped: sh.exe was not found.'
}

$tempRoot = Join-Path $env:TEMP ('rev-adb-test-' + [guid]::NewGuid().ToString())
[void](New-Item -ItemType Directory -Path $tempRoot)
try {
    $fakeAdb = Join-Path $tempRoot 'fake-adb.ps1'
    $fakeCode = @'
$global:LASTEXITCODE = 0
$global:fakeCalls.Add(($args -join ' '))
if ($args[0] -eq 'devices') { return @('List of devices attached', "USB123`tdevice") }
if ($args[0] -ne '-s' -or $args[1] -ne 'USB123') { $global:LASTEXITCODE = 1; return 'Wrong device' }
switch ($args[2]) {
    'root' { $global:fakeRoot = $true; return 'restarting as root' }
    'reboot' { $global:fakeRoot = $false; return }
    'shell' {
        switch ($args[3]) {
            'getprop' {
                switch ($args[4]) {
                    'ro.product.model' { return 'Driver Hub' }
                    'ro.debuggable' { return '1' }
                    'ro.driverhub.os.version' { return 'test' }
                    'sys.boot_completed' { return '1' }
                }
            }
            'id' {
                if ($global:fakeRoot) { return 'uid=0(root)' }
                return 'uid=2000(shell)'
            }
            'cat' {
                return @('axis 0x00 X', 'axis 0x01 Y', 'axis 0x03 Z', 'axis 0x04 RZ',
                    'axis 0x02 LTRIGGER', 'axis 0x05 RTRIGGER', 'key 304 BUTTON_A',
                    'key 305 BUTTON_B', 'key 307 BUTTON_X', 'key 308 BUTTON_Y', 'key 315 BUTTON_START')
            }
            'dumpsys' { return '/data/system/devices/keylayout/Vendor_045e_Product_0b12.kl' }
            default {
                if ($global:fakeRoot -and $args[3] -match 'refusing to remove it') {
                    return 'Matching Xbox mapping removed.'
                }
                if ($global:fakeRoot -and $args[3] -match 'refusing to overwrite') {
                    return 'Mapping installed and matches the built-in layout.'
                }
            }
        }
    }
}
$global:LASTEXITCODE = 1
return 'Unexpected ADB command'
'@
    [System.IO.File]::WriteAllText($fakeAdb, $fakeCode, [System.Text.Encoding]::ASCII)
    function Read-Host { param($Prompt) return $global:fakeAnswer }

    $global:fakeCalls = [System.Collections.Generic.List[string]]::new()
    $global:fakeRoot = $false
    $global:fakeAnswer = 'NO'
    & $installer -AdbPath $fakeAdb -Serial USB123 -Remove
    Assert-True (-not ($global:fakeCalls -match '^-s USB123 root$')) 'Cancelling removal must not request root.'
    Assert-True (-not ($global:fakeCalls -match '^-s USB123 reboot$')) 'Cancelling removal must not reboot.'

    $global:fakeCalls.Clear()
    $global:fakeAnswer = 'YES'
    & $installer -AdbPath $fakeAdb -Serial USB123 -Remove
    Assert-True ([bool]($global:fakeCalls -match '^-s USB123 root$')) 'Confirmed removal must request root.'
    Assert-True ([bool]($global:fakeCalls -match 'refusing to remove it')) 'Confirmed removal must run the guarded removal command.'
    Assert-True ([bool]($global:fakeCalls -match '^-s USB123 reboot$')) 'Confirmed removal must reboot the Driver Hub.'
    Assert-True (-not $global:fakeRoot) 'Removal must leave ADB in non-root mode after reboot.'

    $global:fakeCalls.Clear()
    & $installer -AdbPath $fakeAdb -Serial USB123
    Assert-True ([bool]($global:fakeCalls -match 'refusing to overwrite')) 'Copy must still run the guarded install command.'
    Assert-True ([bool]($global:fakeCalls -match '^-s USB123 reboot$')) 'Copy must still reboot the Driver Hub.'
    Assert-True (-not $global:fakeRoot) 'Copy must leave ADB in non-root mode after reboot.'
} finally {
    Remove-Item -LiteralPath $tempRoot -Recurse -Force
    Remove-Item Function:\Read-Host -ErrorAction SilentlyContinue
    Remove-Variable fakeCalls, fakeRoot, fakeAnswer -Scope Global -ErrorAction SilentlyContinue
}
Write-Host 'Status and removal checks completed without connected hardware.'

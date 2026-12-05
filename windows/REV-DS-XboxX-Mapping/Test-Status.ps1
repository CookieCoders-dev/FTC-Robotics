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
Write-Host 'Status checks passed without connected hardware.'

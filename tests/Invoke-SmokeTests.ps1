[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

function ConvertTo-Hashtable {
    param($InputObject)

    if ($null -eq $InputObject) {
        return $null
    }

    if ($InputObject -is [string] -or $InputObject.GetType().IsPrimitive) {
        return $InputObject
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $hash = @{}
        foreach ($key in $InputObject.Keys) {
            $hash[$key] = ConvertTo-Hashtable -InputObject $InputObject[$key]
        }
        return $hash
    }

    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string]) {
        $items = @()
        foreach ($item in $InputObject) {
            $items += ,(ConvertTo-Hashtable -InputObject $item)
        }
        return $items
    }

    if ($InputObject -is [psobject]) {
        $hash = @{}
        foreach ($property in $InputObject.PSObject.Properties) {
            $hash[$property.Name] = ConvertTo-Hashtable -InputObject $property.Value
        }
        return $hash
    }

    return $InputObject
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$buildScript = Join-Path $repoRoot 'scripts\Build-SingBoxClientConfig.ps1'
$baseConfig = Join-Path $PSScriptRoot 'base-sing-box-config.json'
$tempDir = Join-Path $repoRoot 'tmp\smoke'

New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

$targets = @(
    @{ Platform = 'windows'; Mode = 'smart'; Output = (Join-Path $tempDir 'windows-smart.json') },
    @{ Platform = 'windows'; Mode = 'global'; Output = (Join-Path $tempDir 'windows-global.json') },
    @{ Platform = 'windows'; Mode = 'direct'; Output = (Join-Path $tempDir 'windows-direct.json') },
    @{ Platform = 'android'; Mode = 'smart'; Output = (Join-Path $tempDir 'android-smart.json') },
    @{ Platform = 'ios'; Mode = 'smart'; Output = (Join-Path $tempDir 'ios-smart.json') }
)

foreach ($target in $targets) {
    & $buildScript `
        -Platform $target.Platform `
        -Mode $target.Mode `
        -InputPath $baseConfig `
        -OutputPath $target.Output | Out-Null

    $json = ConvertTo-Hashtable -InputObject (Get-Content -LiteralPath $target.Output -Raw | ConvertFrom-Json)
    if (-not $json.route) {
        throw "Rendered config is missing route section: $($target.Output)"
    }
}

$windowsSmart = ConvertTo-Hashtable -InputObject (Get-Content -LiteralPath (Join-Path $tempDir 'windows-smart.json') -Raw | ConvertFrom-Json)
$androidSmart = ConvertTo-Hashtable -InputObject (Get-Content -LiteralPath (Join-Path $tempDir 'android-smart.json') -Raw | ConvertFrom-Json)
$iosSmart = ConvertTo-Hashtable -InputObject (Get-Content -LiteralPath (Join-Path $tempDir 'ios-smart.json') -Raw | ConvertFrom-Json)
$windowsDirect = ConvertTo-Hashtable -InputObject (Get-Content -LiteralPath (Join-Path $tempDir 'windows-direct.json') -Raw | ConvertFrom-Json)

if ($windowsSmart.route.final -ne 'direct') {
    throw 'windows/smart must finish on direct.'
}

if ($windowsDirect.route.final -ne 'direct') {
    throw 'windows/direct must finish on direct.'
}

if (-not $windowsSmart.route.find_process) {
    throw 'windows/smart must enable route.find_process.'
}

if (-not ($windowsSmart.route.rules | Where-Object { $_.ContainsKey('process_name') })) {
    throw 'windows/smart must contain process_name rules.'
}

if (-not ($androidSmart.route.rules | Where-Object { $_.ContainsKey('package_name') })) {
    throw 'android/smart must contain package_name rules.'
}

if ($iosSmart.route.rules | Where-Object { $_.ContainsKey('package_name') -or $_.ContainsKey('process_name') }) {
    throw 'ios/smart must not contain app-specific routing rules.'
}

Write-Host 'Smoke tests passed.'

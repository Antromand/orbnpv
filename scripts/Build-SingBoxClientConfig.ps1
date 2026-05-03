[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('windows', 'android', 'ios')]
    [string]$Platform,

    [Parameter(Mandatory = $true)]
    [ValidateSet('smart', 'global', 'direct')]
    [string]$Mode,

    [Parameter(Mandatory = $true)]
    [string]$InputPath,

    [Parameter(Mandatory = $true)]
    [string]$OutputPath,

    [string]$ProxyDomainsPath,
    [string]$DirectDomainsPath,
    [string]$WindowsAppsPath,
    [string]$AndroidPackagesPath,
    [string]$ProxyOutboundTag,
    [string]$DirectOutboundTag = 'direct'
)

$ErrorActionPreference = 'Stop'

function Read-RuleList {
    param([string]$Path)

    if (-not $Path) {
        return @()
    }

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Rule list not found: $Path"
    }

    return Get-Content -LiteralPath $Path |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith('#') }
}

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

function Get-DefaultPath {
    param([string]$RelativePath)
    return [System.IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $PSScriptRoot) $RelativePath))
}

function Ensure-List {
    param($Value)

    if ($null -eq $Value) {
        return @()
    }

    if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string] -and $Value -isnot [hashtable]) {
        return @($Value)
    }

    return @($Value)
}

function Get-ProxyTag {
    param(
        [array]$Outbounds,
        [string]$PreferredTag,
        [string]$DirectTag
    )

    $availableTags = @($Outbounds | ForEach-Object { $_.tag } | Where-Object { $_ })

    if ($PreferredTag) {
        if ($availableTags -contains $PreferredTag) {
            return $PreferredTag
        }
        throw "Proxy outbound tag '$PreferredTag' was not found in the base config."
    }

    foreach ($type in @('selector', 'urltest')) {
        $match = $Outbounds | Where-Object { $_.type -eq $type -and $_.tag -and $_.tag -ne $DirectTag } | Select-Object -First 1
        if ($match) {
            return $match.tag
        }
    }

    foreach ($candidate in @('proxy', 'select', 'auto', 'urltest')) {
        if ($availableTags -contains $candidate) {
            return $candidate
        }
    }

    $fallback = $Outbounds |
        Where-Object {
            $_.tag -and
            $_.tag -ne $DirectTag -and
            $_.type -notin @('direct', 'block', 'dns')
        } |
        Select-Object -First 1

    if ($fallback) {
        return $fallback.tag
    }

    throw 'Could not detect a proxy outbound tag from the base config.'
}

function Ensure-Outbounds {
    param(
        [array]$Outbounds,
        [string]$DirectTag
    )

    $updated = @($Outbounds)

    if (-not ($updated | Where-Object { $_.tag -eq $DirectTag })) {
        $updated += @{
            type = 'direct'
            tag  = $DirectTag
        }
    }

    if (-not ($updated | Where-Object { $_.tag -eq 'block' })) {
        $updated += @{
            type = 'block'
            tag  = 'block'
        }
    }

    return $updated
}

function New-RouteRule {
    param(
        [hashtable]$MatchFields,
        [string]$Outbound
    )

    $rule = @{}
    foreach ($key in $MatchFields.Keys) {
        $rule[$key] = $MatchFields[$key]
    }
    $rule.action = 'route'
    $rule.outbound = $Outbound
    return $rule
}

if (-not $ProxyDomainsPath) {
    $ProxyDomainsPath = Get-DefaultPath 'rules\proxy-domains.example.txt'
}
if (-not $DirectDomainsPath) {
    $DirectDomainsPath = Get-DefaultPath 'rules\direct-domains.example.txt'
}
if (-not $WindowsAppsPath) {
    $WindowsAppsPath = Get-DefaultPath 'rules\windows-app-rules.example.txt'
}
if (-not $AndroidPackagesPath) {
    $AndroidPackagesPath = Get-DefaultPath 'rules\android-app-rules.example.txt'
}

$config = ConvertTo-Hashtable -InputObject (Get-Content -LiteralPath $InputPath -Raw | ConvertFrom-Json)

if (-not $config.ContainsKey('outbounds')) {
    throw 'Base config does not contain an outbounds array.'
}

$config.outbounds = Ensure-Outbounds -Outbounds (Ensure-List $config.outbounds) -DirectTag $DirectOutboundTag
$proxyTag = Get-ProxyTag -Outbounds $config.outbounds -PreferredTag $ProxyOutboundTag -DirectTag $DirectOutboundTag

$proxyDomains = Read-RuleList -Path $ProxyDomainsPath
$directDomains = Read-RuleList -Path $DirectDomainsPath
$windowsApps = Read-RuleList -Path $WindowsAppsPath
$androidPackages = Read-RuleList -Path $AndroidPackagesPath

$route = @{}
if ($config.ContainsKey('route') -and $config.route) {
    $route = @{} + $config.route
}

$existingRules = @()
if ($route.ContainsKey('rules') -and $route.rules) {
    $existingRules = Ensure-List $route.rules
}

$managedRules = @()
$managedRules += New-RouteRule -MatchFields @{ ip_is_private = $true } -Outbound $DirectOutboundTag
$managedRules += New-RouteRule -MatchFields @{ domain_suffix = @('localhost', 'local', 'lan', 'home.arpa') } -Outbound $DirectOutboundTag

if ($directDomains.Count -gt 0) {
    $managedRules += New-RouteRule -MatchFields @{ domain_suffix = $directDomains } -Outbound $DirectOutboundTag
}

if ($Mode -ne 'direct') {
    if ($Platform -eq 'windows' -and $windowsApps.Count -gt 0) {
        $managedRules += New-RouteRule -MatchFields @{ process_name = $windowsApps } -Outbound $proxyTag
    }

    if ($Platform -eq 'android' -and $androidPackages.Count -gt 0) {
        $managedRules += New-RouteRule -MatchFields @{ package_name = $androidPackages } -Outbound $proxyTag
    }

    if ($proxyDomains.Count -gt 0) {
        $managedRules += New-RouteRule -MatchFields @{ domain_suffix = $proxyDomains } -Outbound $proxyTag
    }
}

$route.rules = @($managedRules + $existingRules)

switch ($Mode) {
    'global' { $route.final = $proxyTag }
    default  { $route.final = $DirectOutboundTag }
}

if ($Platform -eq 'windows') {
    $route.auto_detect_interface = $true
    $route.find_process = $true
}

if ($Platform -eq 'android') {
    $route.override_android_vpn = $true
}

$config.route = $route

$outputDir = Split-Path -Parent $OutputPath
if ($outputDir) {
    New-Item -ItemType Directory -Force -Path $outputDir | Out-Null
}

$json = $config | ConvertTo-Json -Depth 100
Set-Content -LiteralPath $OutputPath -Value $json -Encoding utf8

Write-Host "Rendered $Platform/$Mode profile to $OutputPath"
Write-Host "Proxy outbound: $proxyTag"
Write-Host "Direct outbound: $DirectOutboundTag"

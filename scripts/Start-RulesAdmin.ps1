[CmdletBinding()]
param(
    [int]$Port = 8877,
    [string]$Host = '127.0.0.1'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

Push-Location $repoRoot
try {
    $env:PORT = [string]$Port
    $env:HOST = $Host
    node .\admin\server.mjs
}
finally {
    Pop-Location
}

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-z0-9][a-z0-9-]{1,62}$')]
    [string]$NodeName,

    [Parameter(Mandatory = $true)]
    [string]$TargetDir,

    [string]$ImageTag = 'v12.0.0',
    [string]$DataDir = './docker-data',
    [string]$TimeZone = 'UTC',
    [string]$RedisPassword,
    [string]$MysqlPassword
)

$ErrorActionPreference = 'Stop'

function New-RandomSecret {
    $bytes = New-Object byte[] 24
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    }
    finally {
        $rng.Dispose()
    }
    return ([System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant())
}

function Write-LfTextFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [string[]]$Lines
    )

    $content = (($Lines -join "`n") + "`n")
    [System.IO.File]::WriteAllText($Path, $content, [System.Text.Encoding]::ASCII)
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$templateDir = Join-Path $repoRoot 'stack\node'
$bootstrapScript = Join-Path $PSScriptRoot 'bootstrap-ubuntu-22.04.sh'
$deployScript = Join-Path $PSScriptRoot 'deploy-hiddify.sh'
$postDeployScript = Join-Path $PSScriptRoot 'post-deploy-hiddify.sh'

if (-not (Test-Path -LiteralPath $templateDir)) {
    throw "Template directory not found: $templateDir"
}

if (-not (Test-Path -LiteralPath $bootstrapScript)) {
    throw "Bootstrap script not found: $bootstrapScript"
}

if (-not (Test-Path -LiteralPath $deployScript)) {
    throw "Deploy script not found: $deployScript"
}

if (-not (Test-Path -LiteralPath $postDeployScript)) {
    throw "Post-deploy script not found: $postDeployScript"
}

if (-not $RedisPassword) {
    $RedisPassword = New-RandomSecret
}

if (-not $MysqlPassword) {
    $MysqlPassword = New-RandomSecret
}

$resolvedTarget = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($TargetDir)
New-Item -ItemType Directory -Force -Path $resolvedTarget | Out-Null

Copy-Item -LiteralPath (Join-Path $templateDir 'docker-compose.yml') -Destination (Join-Path $resolvedTarget 'docker-compose.yml') -Force
Copy-Item -LiteralPath $bootstrapScript -Destination (Join-Path $resolvedTarget 'bootstrap-ubuntu-22.04.sh') -Force
Copy-Item -LiteralPath $deployScript -Destination (Join-Path $resolvedTarget 'deploy-hiddify.sh') -Force
Copy-Item -LiteralPath $postDeployScript -Destination (Join-Path $resolvedTarget 'post-deploy-hiddify.sh') -Force

$dotEnv = @(
    "HIDDIFY_NODE_NAME=$NodeName"
    "HIDDIFY_IMAGE_TAG=$ImageTag"
    "HIDDIFY_DATA_DIR=$DataDir"
    "TZ=$TimeZone"
)

$dockerEnv = @(
    "REDIS_PASSWORD=$RedisPassword"
    "MYSQL_PASSWORD=$MysqlPassword"
    "REDIS_URI_MAIN=redis://:$RedisPassword@redis:6379/0"
    "REDIS_URI_SSH=redis://:$RedisPassword@redis:6379/1"
    "SQLALCHEMY_DATABASE_URI=mysql+mysqldb://hiddifypanel:$MysqlPassword@mariadb/hiddifypanel?charset=utf8mb4"
)

Write-LfTextFile -Path (Join-Path $resolvedTarget '.env') -Lines $dotEnv
Write-LfTextFile -Path (Join-Path $resolvedTarget 'docker.env') -Lines $dockerEnv

Write-Host "Node bundle created: $resolvedTarget"
Write-Host "Next step:"
Write-Host "  1. Copy this directory to the target VPS"
Write-Host "  2. Run sudo ./deploy-hiddify.sh --ssh-port 22 --domain <fqdn> from that copied bundle directory on the VPS"



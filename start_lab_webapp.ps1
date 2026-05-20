[CmdletBinding()]
param(
    [int]$Port = 3310,
    [switch]$OpenBrowser
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$appDir = Join-Path $root 'webapp_ssms'

if (-not (Test-Path -LiteralPath $appDir)) {
    throw "webapp directory not found: $appDir"
}

Push-Location $appDir
try {
    $env:PORT = $Port

    if ($OpenBrowser) {
        Start-Process "http://localhost:$Port"
    }

    npm start
}
finally {
    Pop-Location
}

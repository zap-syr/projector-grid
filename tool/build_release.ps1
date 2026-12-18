<#
.SYNOPSIS
  Local Windows release build of Projector Grid with the device setup values.

.DESCRIPTION
  Builds the Web Access page (unless -SkipWebUi), then runs
  `flutter build windows --release` with the two build defines read from a
  secrets file (see secrets.example.json). The values are never printed.

.PARAMETER SecretsFile
  JSON file with PG_DEVICE_SETUP_ID and PG_DEVICE_SETUP_KEY. Default:
  secrets.json in the repository root.

.PARAMETER BuildName
  Passed on as --build-name when given.

.PARAMETER BuildNumber
  Passed on as --build-number when given.

.PARAMETER SkipWebUi
  Do not run npm ci and npm run build in web_ui/ first.

.EXAMPLE
  powershell -File tool\build_release.ps1 -BuildName 1.2.3 -BuildNumber 45
#>
[CmdletBinding()]
param(
    [string]$SecretsFile,
    [string]$BuildName,
    [string]$BuildNumber,
    [switch]$SkipWebUi
)

$ErrorActionPreference = 'Stop'

function Stop-Build([string]$Message) {
    Write-Host "error: $Message" -ForegroundColor Red
    exit 1
}

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $SecretsFile) {
    $SecretsFile = Join-Path $repoRoot 'secrets.json'
}

if (-not (Test-Path -LiteralPath $SecretsFile -PathType Leaf)) {
    Stop-Build ("secrets file not found: $SecretsFile. Copy secrets.example.json " +
        "to secrets.json and fill it in, or pass -SecretsFile.")
}
# Flutter runs from the repository root, so a relative path must not reach it.
$SecretsFile = (Resolve-Path -LiteralPath $SecretsFile).Path

try {
    $secrets = Get-Content -LiteralPath $SecretsFile -Raw | ConvertFrom-Json
} catch {
    Stop-Build "could not read $SecretsFile as JSON."
}
foreach ($key in 'PG_DEVICE_SETUP_ID', 'PG_DEVICE_SETUP_KEY') {
    $value = $null
    if ($null -ne $secrets) { $value = $secrets.$key }
    if ([string]::IsNullOrWhiteSpace([string]$value)) {
        Stop-Build "$key is missing or empty in $SecretsFile."
    }
}

# Flutter's build tooling rejects '!' in the project path.
if ($repoRoot.Contains('!')) {
    Stop-Build ("the repository path contains '!', which Flutter rejects. " +
        "Create a junction without it (cmd /c mklink /J C:\pgb\build `"$repoRoot`") " +
        "and run this script from there.")
}

Push-Location $repoRoot
try {
    if (-not $SkipWebUi) {
        Push-Location (Join-Path $repoRoot 'web_ui')
        try {
            & npm ci
            if ($LASTEXITCODE -ne 0) { Stop-Build "npm ci failed (exit code $LASTEXITCODE)." }
            & npm run build
            if ($LASTEXITCODE -ne 0) { Stop-Build "npm run build failed (exit code $LASTEXITCODE)." }
        } finally {
            Pop-Location
        }
    }

    $flutterArgs = @('build', 'windows', '--release', "--dart-define-from-file=$SecretsFile")
    # The commit About shows next to the build number; a build outside a git
    # checkout simply has none.
    $commit = (& git rev-parse --short=7 HEAD 2>$null)
    if ($LASTEXITCODE -eq 0 -and $commit) { $flutterArgs += "--dart-define=PG_COMMIT=$commit" }
    if ($BuildName) { $flutterArgs += "--build-name=$BuildName" }
    if ($BuildNumber) { $flutterArgs += "--build-number=$BuildNumber" }

    & flutter @flutterArgs
    if ($LASTEXITCODE -ne 0) { Stop-Build "flutter build failed (exit code $LASTEXITCODE)." }
} finally {
    Pop-Location
}

Write-Host 'Build finished: build\windows\x64\runner\Release'

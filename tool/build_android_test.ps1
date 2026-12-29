# Builds private Android functional-test APKs. Never distribute these artifacts.
[CmdletBinding()]
param(
    [string[]]$EnvFile,
    [switch]$CheckOnly,
    [switch]$Universal,
    [switch]$NoPub
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (!$EnvFile) {
    $EnvFile = @('.env', 'functions/.env', 'functions/.secret.local', 'functions/.env.local') |
        ForEach-Object { Join-Path $root $_ } |
        Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }
}

# Read data only. Never execute or import a developer's shell configuration.
$defines = @{}
foreach ($file in $EnvFile) {
    foreach ($line in [IO.File]::ReadLines((Resolve-Path -LiteralPath $file).Path)) {
        if ($line -match '^\s*(?:export\s+)?(groq|gemini|openrouter)[ _-]*api[ _-]*key\s*=\s*([^#]*)(?:#.*)?$') {
            $name = $Matches[1].ToUpperInvariant() + '_API_KEY'
            $value = $Matches[2].Trim().Trim('"').Trim("'")
            if (!$value) { continue }
            if ($value -notmatch '^[A-Za-z0-9._-]{12,}$') {
                throw "Invalid format for $name in the selected ENV file."
            }
            if ($defines.ContainsKey($name) -and $defines[$name] -cne $value) {
                throw "Conflicting $name values. Select the intended file with -EnvFile."
            }
            $defines[$name] = $value
        }
    }
}
foreach ($name in 'GROQ_API_KEY','GEMINI_API_KEY','OPENROUTER_API_KEY') {
    if (!$defines.ContainsKey($name)) {
        throw "Missing $name. Supply the existing HisabMate ENV file with -EnvFile."
    }
}
if ($CheckOnly) {
    Write-Output 'All three required key names have values. No provider requests were made.'
    return
}

# Forward only the three selected values. No raw key in the shell arguments.
$settings = Join-Path ([IO.Path]::GetTempPath()) ("hisabmate-" + [guid]::NewGuid().ToString('N') + ".json")
Push-Location $root
try {
    [IO.File]::WriteAllText($settings, ($defines | ConvertTo-Json -Compress), [Text.UTF8Encoding]::new($false))
    $options = @('build', 'apk', '--release',
        '--dart-define=ASSISTANT_DIRECT_TEST=true', "--dart-define-from-file=$settings")
    if (!$Universal) { $options += '--split-per-abi' }
    if ($NoPub) { $options += '--no-pub' }
    & flutter.bat @options
    if ($LASTEXITCODE -ne 0) { throw 'Android test build failed.' }
    Write-Warning 'Private test only. Bundled keys can be extracted from these APKs.'
    $pattern = if ($Universal) { 'app-release.apk' } else { 'app-*-release.apk' }
    Get-ChildItem -LiteralPath 'build/app/outputs/flutter-apk' -Filter $pattern |
        Select-Object FullName, Length
} finally {
    if (Test-Path -LiteralPath $settings) { Remove-Item -LiteralPath $settings -Force }
    Pop-Location
}

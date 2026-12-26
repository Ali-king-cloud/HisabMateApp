# Only the child process receives the entered secrets. Never log them or write a file.
$ErrorActionPreference = 'Stop'
$server = New-Object System.Diagnostics.ProcessStartInfo
$server.FileName = (Get-Command node.exe).Source
$server.UseShellExecute = $false
$server.WorkingDirectory = Join-Path $PSScriptRoot 'functions'
$server.Arguments = 'local.js'
foreach ($name in @('GROQ_API_KEY', 'GEMINI_API_KEY')) {
    if (!$server.EnvironmentVariables[$name]) {
        $secret = Read-Host "Enter $name" -AsSecureString
        try {
            $server.EnvironmentVariables[$name] = [System.Net.NetworkCredential]::new('', $secret).Password
        } finally {
            $secret.Dispose()
        }
    }
}
$process = [System.Diagnostics.Process]::Start($server)
$server.EnvironmentVariables.Clear()
try {
    $process.WaitForExit()
} finally {
    if (!$process.HasExited) { $process.Kill() }
    $process.Dispose()
}

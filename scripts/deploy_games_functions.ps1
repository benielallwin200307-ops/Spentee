$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
$FunctionsEnvPath = Join-Path $RepoRoot 'functions\.env'
$HadExistingEnv = Test-Path $FunctionsEnvPath
$OriginalEnvContent = if ($HadExistingEnv) { Get-Content -Raw -Path $FunctionsEnvPath } else { $null }

try {
  if ($HadExistingEnv) {
    $CleanedLines = ($OriginalEnvContent -split "`r?`n") | Where-Object {
      $_ -notmatch '^\s*SPENTEE_FUNCTIONS_SCOPE='
    }
    $NewContent = (($CleanedLines + 'SPENTEE_FUNCTIONS_SCOPE=games') -join "`n").Trim() + "`n"
    Set-Content -Path $FunctionsEnvPath -Value $NewContent -NoNewline
  } else {
    Set-Content -Path $FunctionsEnvPath -Value "SPENTEE_FUNCTIONS_SCOPE=games`n" -NoNewline
  }

  Push-Location $RepoRoot
  firebase deploy --only functions:spenteeConnect,functions:publishDailyConnectPuzzle,functions:spenteeNumix,functions:publishDailyNumixChallenge,functions:spenteeMemora,functions:publishDailyMemoraChallenge
  if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
  }
} finally {
  Pop-Location -ErrorAction SilentlyContinue
  if ($HadExistingEnv) {
    Set-Content -Path $FunctionsEnvPath -Value $OriginalEnvContent -NoNewline
  } elseif (Test-Path $FunctionsEnvPath) {
    Remove-Item -Path $FunctionsEnvPath -Force
  }
}

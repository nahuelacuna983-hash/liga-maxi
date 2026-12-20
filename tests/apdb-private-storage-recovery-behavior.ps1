# Synthetic behavioral test for offline APdB private-file replay on Windows PowerShell 5.1.
# No real user files, no Staging keys, no Supabase connection.
$ErrorActionPreference = 'Stop'
$script = Join-Path (Split-Path -Parent $PSScriptRoot) 'tools\verify-apdb-private-storage-recovery.ps1'
$root = Join-Path $env:TEMP ('apdb-replay-synthetic-' + [guid]::NewGuid().ToString('N'))
$folder = Join-Path $root 'apdb-private-storage-20261220-232357-1095886'
try {
  New-Item -Path $folder -ItemType Directory -Force | Out-Null
  $files = @(
    [Text.Encoding]::UTF8.GetBytes('synthetic-private-file-1'),
    [byte[]](0,1,2,3,4,5,255,254,7,8)
  )
  $entries = @()
  foreach ($i in 0..1) {
    $name = ('object-{0:d4}.bin' -f ($i+1))
    $file = Join-Path $folder $name
    [IO.File]::WriteAllBytes($file, $files[$i])
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    $entries += [ordered]@{
      filename = $name
      bytes = $files[$i].Length
      expected_bytes = $files[$i].Length
      sha256 = $hash
    }
  }
  $manifest = [ordered]@{
    project = 'APdB 2027 STAGING ONLY'
    source_project = 'wffvmthdmmjwspnozyrv'
    snapshot = 'apdb-staging-20261220-225512.dump'
    objects_downloaded = 2
    object_manifest = $entries
  }
  [IO.File]::WriteAllText((Join-Path $folder 'PRIVATE-storage-manifest.json'),
    ($manifest | ConvertTo-Json -Depth 6),(New-Object Text.UTF8Encoding($false)))
  $result = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -BackupDirectory $root)
  if ($LASTEXITCODE -ne 0 -or
      -not (@($result | Where-Object { $_ -like 'PRIVATE_STORAGE_OFFLINE_RESTORE_REREAD:*' }).Count -eq 1)) {
    throw ('Synthetic positive file replay failed: ' + ($result -join ' '))
  }
  $reportLine = @($result | Where-Object { $_ -like 'LOCAL_RESTORE_EVIDENCE:*' })
  if ($reportLine.Count -ne 1) { throw 'Missing successful local restore report' }
  $reportPath = $reportLine[0].Substring('LOCAL_RESTORE_EVIDENCE:'.Length).Trim()
  $report = Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json
  if ($report.restored_files -ne 2 -or
      $report.verdict -ne 'LOCAL_BINARY_REPLAY_PASSED_NOT_OPERATIONAL_GO') {
    throw 'Synthetic positive report incorrect'
  }
  [IO.File]::AppendAllText((Join-Path $folder 'object-0001.bin'),'CORRUPTED')
  # The deliberately corrupted file MUST fail; stderr from a native
  # process is expected here and must not trigger the outer Stop preference.
  $oldPreference = $ErrorActionPreference
  try {
    $ErrorActionPreference = 'Continue'
    $failed = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -BackupDirectory $root 2>&1)
    $failedExit = $LASTEXITCODE
  } finally {
    $ErrorActionPreference = $oldPreference
  }
  if ($failedExit -eq 0) { throw 'Tampered source must fail' }
  # The expected nonzero child process exit must not leak into this successful test.
  $global:LASTEXITCODE = 0
  Write-Output 'APDB_PRIVATE_STORAGE_REPLAY_WINPS_BEHAVIOR_OK'
} finally {
  if (Test-Path -LiteralPath $root) {
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
  }
}

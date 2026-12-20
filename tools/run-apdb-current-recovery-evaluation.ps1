# APdB 2027 - One user-triggered local recovery evaluation:
# fresh read-only Staging backup -> new local disposable DB -> atomic restore -> counts.
# NOT a Storage object-byte recovery, ACL/role equivalence test, or production deploy.
[CmdletBinding()]
param(
  [switch]$ConfirmLocalDisposableWrite,
  [string]$BackupDirectory = (Join-Path $env:USERPROFILE 'Documents\APDB-2027-Backup')
)
$ErrorActionPreference = 'Stop'
if (-not $ConfirmLocalDisposableWrite) {
  throw 'Explicit -ConfirmLocalDisposableWrite is required to create the NEW local test database'
}
if (-not (Test-Path -LiteralPath $BackupDirectory -PathType Container)) {
  throw 'Existing secured backup directory not found'
}
$scriptFiles = @('apdb-staging-backup-local.ps1',
  'verify-apdb-staging-backup-offline.ps1',
  'run-apdb-staging-fresh-backup.ps1',
  'create-apdb-current-local-db.ps1',
  'restore-apdb-local-atomic.ps1',
  'diagnose-apdb-local-restore.ps1')
foreach ($file in $scriptFiles) {
  if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $file) -PathType Leaf)) {
    throw "Missing trusted recovery script: $file"
  }
}
$psExe = (Get-Command powershell.exe -ErrorAction Stop).Source
$before = @(Get-ChildItem -LiteralPath $BackupDirectory -Filter 'apdb-staging-*.dump' -File |
  ForEach-Object { $_.FullName })
Write-Output 'PHASE_1: authorized STAGING-ONLY fresh pg_dump + integrity verification'
& $psExe -NoProfile -NonInteractive:$false -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'run-apdb-staging-fresh-backup.ps1') -BackupDirectory $BackupDirectory
if ($LASTEXITCODE -ne 0) { throw 'PHASE_1_FAILED: fresh Staging backup or integrity precheck' }
$new = @(Get-ChildItem -LiteralPath $BackupDirectory -Filter 'apdb-staging-*.dump' -File |
  Where-Object { $before -notcontains $_.FullName })
if ($new.Count -ne 1) { throw 'REFUSED: expected exactly one newly created Staging backup' }
$base = $new[0].BaseName
$verified = Join-Path $BackupDirectory ($base + '.offline-verification.json')
if (-not (Test-Path -LiteralPath $verified -PathType Leaf)) {
  throw 'REFUSED: new dump lacks its offline verification'
}
$data = Get-Content -LiteralPath $verified -Raw | ConvertFrom-Json
if ($data.archive_integrity_precheck_passed -ne $true) {
  throw 'REFUSED: new dump did not pass integrity verification'
}
Write-Output 'PHASE_2: create second local disposable database (NOT historic DB)'
& $psExe -NoProfile -NonInteractive:$false -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'create-apdb-current-local-db.ps1')
if ($LASTEXITCODE -ne 0) { throw 'PHASE_2_FAILED: refuse restore without dedicated new local DB' }
Write-Output 'PHASE_3: atomic restore of new snapshot into second local database'
& $psExe -NoProfile -NonInteractive:$false -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'restore-apdb-local-atomic.ps1') -BackupDirectory $BackupDirectory -ArchiveBaseName $base -TargetDatabase 'apdb_2027_current_restore_test'
if ($LASTEXITCODE -ne 0) { throw 'PHASE_3_FAILED: see local pg_restore log; do NOT overwrite database' }
Write-Output 'PHASE_4: read-only table, row count and RLS metadata verification'
$report = Join-Path $BackupDirectory ('apdb-current-verified-' + (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff') + '.json')
& $psExe -NoProfile -NonInteractive:$false -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'diagnose-apdb-local-restore.ps1') -Database 'apdb_2027_current_restore_test' -ReportPath $report
if ($LASTEXITCODE -ne 0) { throw 'PHASE_4_FAILED: restored content check failed; inspect local JSON report' }
Write-Output "CURRENT_SNAPSHOT_RESTORE_REPORT: $report"
Write-Output 'SQL_RESTORE_PRECHECK_COMPLETE: yes'
Write-Output 'RECOVERY_VERDICT: NO_GO until Auth/ACL negative tests and actual private Storage file bytes are verified'

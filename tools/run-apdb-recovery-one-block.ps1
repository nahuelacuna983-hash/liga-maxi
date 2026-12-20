# APdB 2027 - ONE local read-only session for existing backup and restored database.
# No DB writes, no restore, no remote connections. Windows PowerShell 5.1+.
[CmdletBinding()]
param(
  [string]$BackupDirectory = (Join-Path $env:USERPROFILE 'Documents\APDB-2027-Backup'),
  [string]$ReportDirectory = (Join-Path $env:USERPROFILE 'Documents\APDB-2027-Backup')
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$verify = Join-Path $PSScriptRoot 'verify-apdb-staging-backup-offline.ps1'
$diagnose = Join-Path $PSScriptRoot 'diagnose-apdb-local-restore.ps1'
if (-not (Test-Path -LiteralPath $verify -PathType Leaf) -or -not (Test-Path -LiteralPath $diagnose -PathType Leaf)) {
  throw 'Required scripts are absent. Use the current APdB 2027 candidate branch.'
}
if (-not (Test-Path -LiteralPath $BackupDirectory -PathType Container)) { throw "Backup directory missing: $BackupDirectory" }
if (-not (Test-Path -LiteralPath $ReportDirectory -PathType Container)) { throw "Report directory missing: $ReportDirectory" }
# Only consider staging dumps with matching named manifest, never guess across unrelated files.
$candidates = @(Get-ChildItem -LiteralPath $BackupDirectory -File -Filter 'apdb-staging-*.dump' |
  Sort-Object LastWriteTimeUtc -Descending)
if ($candidates.Count -lt 1) { throw 'No staging dump found; no diagnosis run' }
$selected = $null
foreach ($candidate in $candidates) {
  $manifest = Join-Path $BackupDirectory ($candidate.BaseName + '.manifest.txt')
  if (Test-Path -LiteralPath $manifest -PathType Leaf) {
    $selected = [pscustomobject]@{ Dump=$candidate.FullName; Manifest=$manifest }
    break
  }
}
if (-not $selected) { throw 'No dump has a same-name manifest; no diagnosis run' }
$runId = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff')
$archiveReport = Join-Path $ReportDirectory ("apdb-offline-archive-$runId.json")
$localReport = Join-Path $ReportDirectory ("apdb-local-catalog-$runId.json")
$summaryReport = Join-Path $ReportDirectory ("apdb-recovery-summary-$runId.json")
foreach ($dest in @($archiveReport,$localReport,$summaryReport)) {
  if (Test-Path -LiteralPath $dest) { throw "Evidence file exists; refusing overwrite: $dest" }
}
$archiveExit = -1
$localExit = -1
$errors = New-Object System.Collections.Generic.List[string]
# Run archive validation without giving any credentials or network addresses.
try {
  & $verify -DumpPath $selected.Dump -ManifestPath $selected.Manifest -ReportPath $archiveReport
  $archiveExit = 0
  if (-not (Test-Path -LiteralPath $archiveReport)) {
    $archiveExit = 1
    $errors.Add('Archive diagnostic did not produce its report')
  }
} catch {
  $archiveExit = 1
  $errors.Add('Archive diagnostic: ' + $_.Exception.Message)
}
# Also check the already-created local restore. Never CREATE, DROP, RESTORE or write SQL.
try {
  & $diagnose -ReportPath $localReport
  $localExit = 0
  if (-not (Test-Path -LiteralPath $localReport)) {
    $localExit = 1
    $errors.Add('Local database diagnostic did not produce its report')
  }
} catch {
  $localExit = 1
  $errors.Add('Local database diagnostic: ' + $_.Exception.Message)
}
$archiveData = $null
$localData = $null
if (Test-Path -LiteralPath $archiveReport) {
  try { $archiveData = Get-Content -LiteralPath $archiveReport -Raw | ConvertFrom-Json }
  catch { $errors.Add('Could not parse archive JSON report') }
}
if (Test-Path -LiteralPath $localReport) {
  try { $localData = Get-Content -LiteralPath $localReport -Raw | ConvertFrom-Json }
  catch { $errors.Add('Could not parse local JSON report') }
}
$archiveOK = ($archiveData -and $archiveData.archive_integrity_precheck_passed -eq $true)
$localOK = ($localData -and $localData.core_catalog_precheck_passed -eq $true)
# Both prechecks passing NEVER certifies operational recovery or Storage object bytes.
$summary = [ordered]@{
  project = 'APdB 2027'
  scope = 'LOCAL_READ_ONLY_DIAGNOSIS'
  checked_utc = (Get-Date).ToUniversalTime().ToString('o')
  dump_filename = [IO.Path]::GetFileName($selected.Dump)
  archive_precheck_passed = [bool]$archiveOK
  local_core_catalog_precheck_passed = [bool]$localOK
  archive_diagnostic_status = $archiveExit
  local_diagnostic_status = $localExit
  storage_private_bytes_verified = $false
  auth_acl_operational_recovery_verified = $false
  hosted_permission_negative_tests_verified = $false
  publication_authorized = $false
  verdict = 'NO_GO_OPERATIONAL_RECOVERY_NOT_CERTIFIED'
  artifacts = [ordered]@{
    archive_report = if ($archiveData) { [IO.Path]::GetFileName($archiveReport) } else { $null }
    local_report = if ($localData) { [IO.Path]::GetFileName($localReport) } else { $null }
  }
  errors = @($errors.ToArray())
}
[IO.File]::WriteAllText([IO.Path]::GetFullPath($summaryReport),
  ($summary | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding($false)))
Write-Output "APDB_ONE_BLOCK_SUMMARY: $summaryReport"
Write-Output "ARCHIVE_PRECHECK: $archiveOK"
Write-Output "LOCAL_CORE_CATALOG_PRECHECK: $localOK"
Write-Output 'FINAL_VERDICT: NO_GO_OPERATIONAL_RECOVERY_NOT_CERTIFIED'
Write-Output 'No hosted database changes. No local database writes. Storage bytes not restored.'
if (-not $archiveOK -or -not $localOK) { exit 2 }

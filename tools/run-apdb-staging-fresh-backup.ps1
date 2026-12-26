# APdB 2027 - Create and verify a FRESH STAGING-ONLY database dump.
# Read-only for hosted Staging. Never accesses Production. No Storage object bytes.
[CmdletBinding()]
param(
  [string]$BackupDirectory = (Join-Path $env:USERPROFILE 'Documents\APDB-2027-Backup')
)
$ErrorActionPreference = 'Stop'
$pgBin = 'C:\Program Files\PostgreSQL\17\bin'
foreach ($tool in @('pg_dump.exe','pg_restore.exe')) {
  if (-not (Test-Path -LiteralPath (Join-Path $pgBin $tool))) {
    throw "Required PostgreSQL 17 client missing: $tool"
  }
}
$backupScript = Join-Path $PSScriptRoot 'apdb-staging-backup-local.ps1'
$verifyScript = Join-Path $PSScriptRoot 'verify-apdb-staging-backup-offline.ps1'
foreach ($file in @($backupScript,$verifyScript)) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
    throw "Required APdB script missing: $file"
  }
}
if (-not (Test-Path -LiteralPath $BackupDirectory -PathType Container)) {
  throw 'Backup directory missing; refusing to create new unprotected location'
}
$oldPath = $env:PATH
$oldHost = $env:PGHOST
$oldPort = $env:PGPORT
$oldUser = $env:PGUSER
$oldDb = $env:PGDATABASE
$oldSsl = $env:PGSSLMODE
$oldPassword = $env:PGPASSWORD
$secure = $null
$ptr = [IntPtr]::Zero
try {
  $env:PATH = "$pgBin;$oldPath"
  $env:PGHOST = 'db.wffvmthdmmjwspnozyrv.supabase.co'
  $env:PGPORT = '5432'
  $env:PGUSER = 'postgres'
  $env:PGDATABASE = 'postgres'
  $env:PGSSLMODE = 'require'
  $secure = Read-Host 'Password DATABASE of authorized APdB 2027 STAGING ONLY (NOT local)' -AsSecureString
  $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
  $ptr = [IntPtr]::Zero
  $secure.Dispose()
  $secure = $null

  $before = @(Get-ChildItem -LiteralPath $BackupDirectory -Filter 'apdb-staging-*.dump' -File |
    ForEach-Object { $_.FullName })
  & $backupScript -OutputDirectory $BackupDirectory
  if (-not $?) { throw 'New staging backup process failed' }
  $after = @(Get-ChildItem -LiteralPath $BackupDirectory -Filter 'apdb-staging-*.dump' -File |
    Where-Object { $before -notcontains $_.FullName } | Sort-Object LastWriteTimeUtc -Descending)
  if ($after.Count -ne 1) { throw "Expected one fresh archive, found $($after.Count)" }
  $dump = $after[0].FullName
  $manifest = Join-Path $BackupDirectory ($after[0].BaseName + '.manifest.txt')
  if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { throw 'Missing new backup manifest' }
  $report = Join-Path $BackupDirectory ($after[0].BaseName + '.offline-verification.json')
  if (Test-Path -LiteralPath $report) { throw 'REFUSED: verification report already exists' }
  & $verifyScript -DumpPath $dump -ManifestPath $manifest -ReportPath $report
  if (-not $?) { throw 'Fresh backup verification failed; inspect JSON report' }
  $json = Get-Content -LiteralPath $report -Raw | ConvertFrom-Json
  if ($json.archive_integrity_precheck_passed -ne $true) {
    throw 'Fresh backup SHA/size/catalog/source precheck FAILED'
  }
  Write-Output "FRESH_STAGING_BACKUP_VERIFIED: $([IO.Path]::GetFileName($dump))"
  Write-Output "FRESH_BACKUP_EVIDENCE: $report"
  Write-Output 'RECOVERY_VERDICT: NO_GO until isolated restore, roles/ACL, Auth and private Storage bytes'
} finally {
  if ($ptr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
  if ($secure) { $secure.Dispose() }
  $env:PATH = $oldPath
  $env:PGHOST = $oldHost
  $env:PGPORT = $oldPort
  $env:PGUSER = $oldUser
  $env:PGDATABASE = $oldDb
  $env:PGSSLMODE = $oldSsl
  $env:PGPASSWORD = $oldPassword
}

# APdB 2027 - Offline verification and file restoration rehearsal.
# No API calls, no DB connections, no uploads, no deletions, and no source writes.
[CmdletBinding()]
param(
 [string]$BackupDirectory = (Join-Path $env:USERPROFILE 'Documents\APDB-2027-Backup'),
 [string]$ExportFolderName = 'apdb-private-storage-20261220-232357-1095886'
)
$ErrorActionPreference = 'Stop'
if ($ExportFolderName -ne 'apdb-private-storage-20261220-232357-1095886') {
  throw 'REFUSED: unexpected original protected Storage export folder'
}
$source = Join-Path $BackupDirectory $ExportFolderName
$manifestPath = Join-Path $source 'PRIVATE-storage-manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
  throw 'REFUSED: original private Storage manifest missing'
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
if ($manifest.project -ne 'APdB 2027 STAGING ONLY' -or
    $manifest.source_project -ne 'wffvmthdmmjwspnozyrv' -or
    $manifest.snapshot -ne 'apdb-staging-20261220-225512.dump') {
  throw 'REFUSED: manifest is not the verified APdB 2027 Staging snapshot'
}
$entries = @($manifest.object_manifest)
if ([int]$manifest.objects_downloaded -ne 2 -or $entries.Count -ne 2) {
  throw 'REFUSED: exactly two archived private objects required'
}
$expectedFiles = @('object-0001.bin','object-0002.bin')
foreach ($i in 0..1) {
  $entry = $entries[$i]
  if ($entry.filename -ne $expectedFiles[$i]) { throw 'REFUSED: unexpected archive filename' }
  if ([string]$entry.sha256 -notmatch '^[A-Fa-f0-9]{64}$') { throw 'REFUSED: missing SHA256 digest' }
  if ($null -eq $entry.bytes -or [int64]$entry.bytes -lt 0) { throw 'REFUSED: invalid size' }
  $original = Join-Path $source $expectedFiles[$i]
  if (-not (Test-Path -LiteralPath $original -PathType Leaf)) { throw 'REFUSED: private archive binary missing' }
  if ((Get-Item -LiteralPath $original).Length -ne [int64]$entry.bytes) {
    throw 'REFUSED: private archive size mismatch'
  }
  $actual = (Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash
  if ($actual -ne [string]$entry.sha256) { throw 'REFUSED: original private archive SHA256 mismatch' }
  if ($null -ne $entry.expected_bytes -and [int64]$entry.expected_bytes -ne [int64]$entry.bytes) {
    throw 'REFUSED: source Storage metadata size mismatch'
  }
}
# Restore the files into a new, separate restricted Windows folder.
$dest = Join-Path $BackupDirectory ('apdb-storage-recovery-rehearsal-' +
  (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff'))
if (Test-Path -LiteralPath $dest) { throw 'REFUSED: destination already exists' }
New-Item -ItemType Directory -Path $dest | Out-Null
$identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
$acl = New-Object Security.AccessControl.DirectorySecurity
$acl.SetAccessRuleProtection($true,$false)
$inherit = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
  [Security.AccessControl.InheritanceFlags]::ObjectInherit
$rule = New-Object Security.AccessControl.FileSystemAccessRule(
  $identity,[Security.AccessControl.FileSystemRights]::FullControl,
  $inherit,[Security.AccessControl.PropagationFlags]::None,
  [Security.AccessControl.AccessControlType]::Allow)
$acl.AddAccessRule($rule)
[IO.Directory]::SetAccessControl($dest,$acl)
$checks = @()
foreach ($i in 0..1) {
  $entry = $entries[$i]
  $from = Join-Path $source $expectedFiles[$i]
  $to = Join-Path $dest $expectedFiles[$i]
  Copy-Item -LiteralPath $from -Destination $to -ErrorAction Stop
  $bytes = [IO.File]::ReadAllBytes($to)
  $sha = (Get-FileHash -LiteralPath $to -Algorithm SHA256).Hash
  if ($sha -ne [string]$entry.sha256 -or $bytes.Length -ne [int64]$entry.bytes) {
    throw 'NO_GO: restored local file failed independent byte reread and digest check'
  }
  $checks += [ordered]@{ index = $i + 1; bytes = $bytes.Length; sha256_match = $true }
  Write-Output ('PRIVATE_STORAGE_LOCAL_REREAD_OK: ' + ($i + 1) + '/2')
}
$report = [ordered]@{
 project = 'APdB 2027 STAGING ONLY'
 mode = 'OFFLINE_BINARY_RESTORE_REHEARSAL'
 checked_utc = (Get-Date).ToUniversalTime().ToString('o')
 restored_files = 2
 files = $checks
 limitations = @(
   'Local file copies and byte reread ONLY; not a Supabase Storage service restore',
   'Does not validate Auth JWT, ACL equivalence or cross-team access',
   'Digest derived from original downloaded manifest; no independent remote hash'
 )
 verdict = 'LOCAL_BINARY_REPLAY_PASSED_NOT_OPERATIONAL_GO'
}
$reportPath = Join-Path $dest 'recovery-local-report.json'
[IO.File]::WriteAllText($reportPath,($report | ConvertTo-Json -Depth 6),(New-Object Text.UTF8Encoding($false)))
Write-Output 'PRIVATE_STORAGE_OFFLINE_RESTORE_REREAD: 2/2 verified'
Write-Output "LOCAL_RESTORE_EVIDENCE: $reportPath"
Write-Output 'OPERATIONAL_VERDICT: NO_GO until isolated Supabase Storage service replay and real role checks'

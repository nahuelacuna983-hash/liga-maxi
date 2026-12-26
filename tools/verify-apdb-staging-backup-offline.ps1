# APdB 2027 - Offline validation of a staging backup package (Windows PowerShell 5.1+).
# Never connects to any database. Does not restore, upload, download or alter source files.
# This is a PRECHECK, not evidence of operational recovery or authorization to deploy.
[CmdletBinding()]
param(
  [Parameter(Mandatory=$true)][string]$DumpPath,
  [Parameter(Mandatory=$true)][string]$ManifestPath,
  [Parameter(Mandatory=$true)][string]$ReportPath,
  [string]$StorageEvidencePath
)
$ErrorActionPreference = 'Stop'
function FullExistingFile([string]$Path, [string]$Label) {
  $item = Get-Item -LiteralPath $Path -ErrorAction Stop
  if ($item.PSIsContainer) { throw "$Label must be a file" }
  return $item.FullName
}
function WriteReport($Object, [string]$Destination) {
  $json = $Object | ConvertTo-Json -Depth 10
  $parent = Split-Path -Parent $Destination
  if ($parent -and -not (Test-Path -LiteralPath $parent)) {
    throw "Report parent directory does not exist: $parent"
  }
  # Never overwrite existing evidence (including files equal to inputs).
  if (Test-Path -LiteralPath $Destination) { throw "Report already exists: $Destination" }
  [System.IO.File]::WriteAllText($Destination, $json, (New-Object System.Text.UTF8Encoding($false)))
}
$dump = FullExistingFile $DumpPath 'Dump'
$manifest = FullExistingFile $ManifestPath 'Manifest'
$reportFull = [System.IO.Path]::GetFullPath($ReportPath)
if ($reportFull -eq $dump -or $reportFull -eq $manifest) { throw 'Report must not replace an input' }
$storage = $null
if ($StorageEvidencePath) {
  $storage = FullExistingFile $StorageEvidencePath 'Storage evidence'
  if ($reportFull -eq $storage) { throw 'Report must not replace Storage evidence' }
}
$manifestLines = Get-Content -LiteralPath $manifest
$manifestText = $manifestLines -join "`n"
$hashMatch = [regex]::Match($manifestText, '(?im)^SHA256:\s*([0-9a-f]{64})\s*$')
if (-not $hashMatch.Success) { throw 'Manifest missing a well-formed SHA256 entry' }
$expectedHash = $hashMatch.Groups[1].Value.ToUpperInvariant()
$actualHash = (Get-FileHash -LiteralPath $dump -Algorithm SHA256).Hash.ToUpperInvariant()
$lengthMatch = [regex]::Match($manifestText, '(?im)^Bytes:\s*(\d+)\s*$')
$expectedBytes = if ($lengthMatch.Success) { [long]::Parse($lengthMatch.Groups[1].Value) } else { $null }
$actualBytes = (Get-Item -LiteralPath $dump).Length
$pgRestore = Get-Command pg_restore -ErrorAction Stop
$version = ((& $pgRestore.Source --version) -join ' ')
if ($LASTEXITCODE -ne 0) { throw 'pg_restore --version failed' }
$catalog = @(& $pgRestore.Source --list $dump 2>&1)
if ($LASTEXITCODE -ne 0) { throw ('pg_restore --list failed: ' + ($catalog -join ' ')) }
$rows = @($catalog | Where-Object { $_ -match '^\s*\d+;\s+\d+\s+\d+\s+' })
$schemas = @('public','auth','storage','supabase_migrations')
$schemaHits = [ordered]@{}
$dataHits = [ordered]@{}
foreach ($schema in $schemas) {
  $escaped = [regex]::Escape($schema)
  $schemaHits[$schema] = @($rows | Where-Object { $_ -match ("\s$escaped\s") }).Count
  $dataHits[$schema] = @($rows | Where-Object { $_ -match ("\bTABLE DATA\s+$escaped\s") }).Count
}
$issues = New-Object System.Collections.Generic.List[string]
if ($actualHash -ne $expectedHash) { $issues.Add('SHA256 mismatch: dump does not match manifest') }
if ($null -eq $expectedBytes -or $actualBytes -ne $expectedBytes) {
  $issues.Add('Missing or mismatched Bytes in manifest')
}
if ($manifestText -notmatch 'Project:\s*APdB 2027 Staging ONLY' -or
    $manifestText -notmatch 'Host:\s*db\.wffvmthdmmjwspnozyrv\.supabase\.co') {
  $issues.Add('Manifest does not identify the approved staging source')
}
if ($rows.Count -eq 0) { $issues.Add('Archive catalog contains no recognized entries') }
$requiredCatalogPresent = $true
foreach ($schema in $schemas) {
  if ($schemaHits[$schema] -eq 0) { $requiredCatalogPresent = $false; $issues.Add("Missing catalog entries for schema: $schema") }
}
foreach ($schema in @('public','auth','storage')) {
  if ($dataHits[$schema] -eq 0) { $requiredCatalogPresent = $false; $issues.Add("No TABLE DATA entries for schema: $schema") }
}
if ($manifestText -match '(?i)Storage object bytes require a separate') {
  $issues.Add('Original backup manifest explicitly excludes Storage object bytes')
}
if (-not $storage) { $issues.Add('No separate Storage object-byte evidence supplied') }
# An arbitrary file path is NOT proof that private objects are captured or restorable.
if ($storage) { $issues.Add('Storage evidence supplied but its object inventory, integrity and restore remain unverified') }
# --no-owner and --no-acl are used by the official staging-only dump creator.
$issues.Add('Role/owner/ACL recovery not established by this dump verifier')
$issues.Add('Database/Auth/Storage operational restore has not been performed or verified')
$archivePrecheckPassed = ($actualHash -eq $expectedHash -and $null -ne $expectedBytes -and $actualBytes -eq $expectedBytes -and $rows.Count -gt 0 -and $requiredCatalogPresent -and $manifestText -match 'Project:\s*APdB 2027 Staging ONLY' -and $manifestText -match 'Host:\s*db\.wffvmthdmmjwspnozyrv\.supabase\.co')
$report = [ordered]@{
  project = 'APdB 2027 Staging'
  checked_utc = (Get-Date).ToUniversalTime().ToString('o')
  mode = 'OFFLINE_READ_ONLY'
  verdict = 'NO_GO_OPERATIONAL_RECOVERY_NOT_CERTIFIED'
  archive_integrity_precheck_passed = [bool]$archivePrecheckPassed
  archive_sha256_matches_manifest = ($actualHash -eq $expectedHash)
  archive_bytes_match_manifest = ($null -ne $expectedBytes -and $actualBytes -eq $expectedBytes)
  archive_bytes = $actualBytes
  pg_restore_version = $version
  catalog_entries = $rows.Count
  schema_catalog_entries = $schemaHits
  schema_table_data_entries = $dataHits
  separate_storage_evidence_provided = [bool]$storage
  issues = @($issues.ToArray())
  notes = 'Never publish this report with personal data. Storage object metadata does not include object bytes. Successful catalog inspection does not prove restoration.'
}
WriteReport $report $reportFull
Write-Output "APDB_BACKUP_OFFLINE_PRECHECK_WRITTEN: $reportFull"
Write-Output "VERDICT: $($report.verdict)"
Write-Output "SHA256_MATCH: $($report.archive_sha256_matches_manifest)"
Write-Output "TABLE_DATA_ENTRIES: $($dataHits['public']) public, $($dataHits['auth']) auth, $($dataHits['storage']) storage"
if (-not $archivePrecheckPassed) { exit 2 }

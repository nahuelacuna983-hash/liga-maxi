# APdB 2027 - Diagnose existing local restore. NO database writes.
# Works with Windows PowerShell 5.1. NEVER uses a hosted endpoint.
[CmdletBinding()]
param(
  [ValidateSet('apdb_2027_restore_test','apdb_2027_current_restore_test')]
  [string]$Database = 'apdb_2027_restore_test',
  [int]$Port = 5433,
  [string]$HostName = '127.0.0.1',
  [Parameter(Mandatory=$true)][string]$ReportPath
)
$ErrorActionPreference = 'Stop'
if ($HostName -ne '127.0.0.1' -and $HostName -ne 'localhost') { throw 'REFUSED: local host only' }
if ($Port -ne 5433) { throw 'REFUSED: expected local PostgreSQL 17 test instance on port 5433' }
if ($Database -notin @('apdb_2027_restore_test','apdb_2027_current_restore_test')) { throw 'REFUSED: unexpected database name' }
if (Test-Path -LiteralPath $ReportPath) { throw 'REFUSED: report already exists; never overwrite evidence' }
$psql = Get-Command psql -ErrorAction Stop
$version = (& $psql.Source --version) -join ' '
if ($LASTEXITCODE -ne 0 -or $version -notmatch 'PostgreSQL\) 17\.') { throw "PostgreSQL 17 psql required: $version" }
$oldMode = $env:PGSSLMODE
$oldTimeout = $env:PGCONNECT_TIMEOUT
$oldPassword = $env:PGPASSWORD
$secret = $null
$pointer = [IntPtr]::Zero
# Prompt only for the LOCAL postgres account. Never echo, persist or upload this value.
try {
  $secret = Read-Host 'Password LOCAL de PostgreSQL 17 (usuario postgres; NO usar la de Supabase)' -AsSecureString
  $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
} finally {
  if ($pointer -ne [IntPtr]::Zero) {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
  }
  if ($secret) { $secret.Dispose() }
}
try {
  $env:PGSSLMODE = 'disable'
  $env:PGCONNECT_TIMEOUT = '5'
  # PowerShell 5.1: interpolate options before building the native-argument array.
  # Inline concatenations in an array can become separate CLI arguments.
  $connection = @(
    '--no-psqlrc', '--set=ON_ERROR_STOP=1',
    '--tuples-only', '--no-align', '--username=postgres',
    "--host=$HostName", "--port=$Port", "--dbname=$Database"
  )
  function ReadScalar([string]$sql) {
    $raw = @(& $psql.Source @connection "--command=$sql" 2>&1)
    if ($LASTEXITCODE -ne 0) { throw ('Local readonly SQL failed: ' + ($raw -join ' ')) }
    return (($raw -join "`n").Trim())
  }
  $identity = ReadScalar 'SELECT current_database()'
  if ($identity -ne $Database) { throw "REFUSED: connected to $identity" }
  $serverVersion = ReadScalar 'SHOW server_version'
  if ($serverVersion -notmatch '^17\.') { throw "REFUSED: local server must be PostgreSQL 17: $serverVersion" }
  $schemaRows = ReadScalar "SELECT n.nspname || ':' || count(c.oid) FILTER (WHERE c.relkind IN ('r','p')) FROM pg_namespace n LEFT JOIN pg_class c ON c.relnamespace=n.oid WHERE n.nspname IN ('public','auth','storage','supabase_migrations') GROUP BY n.nspname ORDER BY n.nspname"
  $objects = [ordered]@{}
  foreach ($line in ($schemaRows -split "`n")) {
    if ($line -match '^([^:]+):(\d+)$') { $objects[$Matches[1]] = [int]$Matches[2] }
  }
  foreach ($schema in @('public','auth','storage','supabase_migrations')) {
    if (-not $objects.Contains($schema)) { $objects[$schema] = 0 }
  }
  $core = ReadScalar "SELECT (to_regclass('public.team_players') IS NOT NULL)::text || ',' || (to_regclass('auth.users') IS NOT NULL)::text || ',' || (to_regclass('storage.objects') IS NOT NULL)::text || ',' || (to_regclass('public.apdb_player_eligibility_events') IS NOT NULL)::text"
  # Fixed metadata and aggregate counts only: do not export personal or document records.
  $rowCounts = [ordered]@{}
  $tableNames = @('public.team_players','auth.users','storage.objects',
    'supabase_migrations.schema_migrations','public.apdb_player_eligibility_events')
  foreach ($table in $tableNames) {
    if ((ReadScalar ("SELECT (to_regclass('" + $table + "') IS NOT NULL)::text")) -eq 'true') {
      $rowCounts[$table] = [int64](ReadScalar ("SELECT count(*)::bigint FROM " + $table))
    } else {
      $rowCounts[$table] = $null
    }
  }
  $rlsSummary = ReadScalar "SELECT count(*)::text || ',' || count(*) FILTER (WHERE c.relrowsecurity)::text FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname IN ('public','auth','storage') AND c.relkind IN ('r','p')"
  $roles = ReadScalar "SELECT count(*)::text FROM pg_roles WHERE rolname IN ('anon','authenticated','authenticator','service_role','supabase_auth_admin','supabase_storage_admin')"
  $coreFlags = @($core -split ',')
  $historicalCorePresent = ($coreFlags.Count -eq 4 -and
    $coreFlags[0] -eq 'true' -and $coreFlags[1] -eq 'true' -and $coreFlags[2] -eq 'true')
  # Eligibility events were introduced after the known 2026-12-12 archive.
  $verified = ($objects['public'] -gt 0 -and $objects['auth'] -gt 0 -and
    $objects['storage'] -gt 0 -and $objects['supabase_migrations'] -gt 0 -and
    $historicalCorePresent)
  $snapshotType = if ($Database -eq 'apdb_2027_current_restore_test') { 'current_candidate' } else { 'historical_20261212' }
  $report = [ordered]@{
    project = 'APdB 2027'
    mode = 'LOCAL_CATALOG_READ_ONLY'
    checked_utc = (Get-Date).ToUniversalTime().ToString('o')
    database = $identity
    postgres_server_version = $serverVersion
    tables_by_schema = $objects
    core_tables_exist = $core
    restored_row_counts = $rowCounts
    rls_table_summary_total_enabled = $rlsSummary
    counts_are_aggregates_only = $true
    expected_managed_roles_found = [int]$roles
    core_catalog_precheck_passed = [bool]$verified
    historical_20261212_core_catalog_precheck_passed = [bool]$verified
    current_core_catalog_precheck_passed = [bool]($verified -and $coreFlags.Count -eq 4 -and $coreFlags[3] -eq 'true')
    database_snapshot_type = $snapshotType
    post_backup_eligibility_events_present = ($coreFlags.Count -eq 4 -and $coreFlags[3] -eq 'true')
    placeholder_roles_are_not_supabase_operational_security = $true
    verdict = 'NO_GO_RESTORE_AND_MANAGED_SECURITY_NOT_CERTIFIED'
    limitations = @('Historical schema presence is checked against the December 12 dump, not current Staging',
      'Missing eligibility_events is expected in the older archive and does not prove restoration failure',
      'Local NOLOGIN bootstrap roles do not reproduce managed Supabase privileges',
      'Does not test ACL equivalence, Auth sessions, Storage bytes or rollback',
      'A nonempty catalog does not prove data integrity or functional Supabase restore')
  }
  $dir = Split-Path -Parent ([System.IO.Path]::GetFullPath($ReportPath))
  if (-not (Test-Path -LiteralPath $dir)) { throw "Report parent directory missing: $dir" }
  $json = $report | ConvertTo-Json -Depth 8
  [System.IO.File]::WriteAllText([System.IO.Path]::GetFullPath($ReportPath),$json,(New-Object System.Text.UTF8Encoding($false)))
  Write-Output "LOCAL_RESTORE_DIAGNOSIS_WRITTEN: $ReportPath"
  Write-Output "HISTORICAL_20261212_CORE_CATALOG_PRECHECK: $verified"
  Write-Output "POST_BACKUP_ELIGIBILITY_EVENTS_PRESENT: $($report.post_backup_eligibility_events_present)"
  Write-Output "TABLES: public=$($objects['public']) auth=$($objects['auth']) storage=$($objects['storage'])"
  Write-Output "ROW_COUNTS: team_players=$($rowCounts['public.team_players']) auth_users=$($rowCounts['auth.users']) storage_objects=$($rowCounts['storage.objects'])"
  Write-Output "VERDICT: $($report.verdict)"
  if (-not $verified) { exit 2 }
} finally {
  $env:PGSSLMODE = $oldMode
  $env:PGCONNECT_TIMEOUT = $oldTimeout
  $env:PGPASSWORD = $oldPassword
}

# APdB 2027. Export exact PRIVATE Storage bytes from authorized STAGING ONLY.
# One-way GET, no writes on hosted project. Local files are sensitive; encrypt folder.
[CmdletBinding()]
param(
  [string]$BackupDirectory = (Join-Path $env:USERPROFILE 'Documents\APDB-2027-Backup')
)
$ErrorActionPreference = 'Stop'
$hostName = '127.0.0.1'
$port = 5433
$dbName = 'apdb_2027_current_restore_test'
$projectRef = 'wffvmthdmmjwspnozyrv'
$psql = 'C:\Program Files\PostgreSQL\17\bin\psql.exe'
if (-not (Test-Path -LiteralPath $psql -PathType Leaf)) { throw 'PostgreSQL 17 psql.exe missing' }
if (-not (Test-Path -LiteralPath $BackupDirectory -PathType Container)) { throw 'Existing backup directory not found' }
$oldPass = $env:PGPASSWORD
$oldSsl = $env:PGSSLMODE
$localPassword = $null
$stagingKey = $null
$pointer = [IntPtr]::Zero
$httpHeaders = $null
try {
  $localPassword = Read-Host 'Password LOCAL PostgreSQL 17 postgres (NOT Supabase)' -AsSecureString
  $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($localPassword)
  $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
  $pointer = [IntPtr]::Zero
  $localPassword.Dispose()
  $localPassword = $null
  $env:PGSSLMODE = 'disable'
  $dbArgs = @("--host=$hostName","--port=$port","--dbname=$dbName",
    '--username=postgres','--no-password','--no-psqlrc','--tuples-only',
    '--no-align','--set=ON_ERROR_STOP=1')
  $identity = @(& $psql @dbArgs "--command=SELECT current_database() || '|' || inet_server_port() || '|' || current_setting('server_version')" 2>&1)
  if ($LASTEXITCODE -ne 0 -or ($identity -join '').Trim() -ne 'apdb_2027_current_restore_test|5433|17.12') {
    throw ('REFUSED: expected restored local PG17.12 DB on 127.0.0.1:5433: ' + ($identity -join ' '))
  }
  # Fixed SQL; source is the 2026-12-20 restored database, not arbitrary remote paths.
  # The private object names are NEVER printed or transmitted in output/logs.
  $query = "SELECT COALESCE(json_agg(json_build_object('bucket',o.bucket_id,'name',o.name,'expected_bytes',o.metadata->>'size') ORDER BY o.id),'[]'::json)::text FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id WHERE b.public=false"
  $raw = @(& $psql @dbArgs "--command=$query" 2>&1)
  if ($LASTEXITCODE -ne 0) { throw 'REFUSED: cannot read private Storage inventory from local restored DB' }
  # Windows PowerShell 5.1 may return a JSON array as ONE pipeline item.
  # Enumerate the decoded array explicitly to avoid a false count of 1.
  $decoded = ConvertFrom-Json -InputObject (($raw -join '').Trim())
  $objects = New-Object System.Collections.ArrayList
  foreach ($entry in $decoded) { [void]$objects.Add($entry) }
  $rowCountRaw = @(& $psql @dbArgs "--command=SELECT count(*) FROM storage.objects o JOIN storage.buckets b ON b.id=o.bucket_id WHERE b.public=false" 2>&1)
  if ($LASTEXITCODE -ne 0) { throw 'REFUSED: local private object count query failed' }
  $rowCount = ($rowCountRaw -join '').Trim()
  if ($rowCount -ne '2' -or $objects.Count -ne 2) {
    throw ("REFUSED: expected 2 private objects; SQL count " + $rowCount +
      ", decoded JSON entries " + $objects.Count)
  }
  Write-Output 'PRIVATE_STORAGE_INVENTORY: 2 private objects confirmed in local SQL and JSON'
  foreach ($obj in $objects) {
    if ([string]::IsNullOrWhiteSpace($obj.bucket) -or
        [string]::IsNullOrWhiteSpace($obj.name)) { throw 'REFUSED: missing private object identity' }
  }
  # Do NOT accept public/publishable or production keys for this privileged export.
  $stagingKey = Read-Host "Legacy SERVICE_ROLE KEY of STAGING project $projectRef ONLY (hidden; never paste in chat)" -AsSecureString
  $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($stagingKey)
  $key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
  [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
  $pointer = [IntPtr]::Zero
  $stagingKey.Dispose()
  $stagingKey = $null
  # Legacy service_role JWT only: avoid trying modern sb_secret credentials as Bearer.
  if ($key -notmatch '^eyJ[A-Za-z0-9_-]+[.]eyJ[A-Za-z0-9_-]+[.][A-Za-z0-9_-]+$') {
    throw 'REFUSED: expected legacy JWT service_role key; modern secret API keys are not accepted here'
  }
  $jwtPayload = $key.Split('.')[1].Replace('-','+').Replace('_','/')
  $jwtPayload += ('=' * ((4 - $jwtPayload.Length % 4) % 4))
  $claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($jwtPayload)) | ConvertFrom-Json
  if ($claims.role -ne 'service_role' -or $claims.ref -ne $projectRef) {
    throw 'REFUSED: key does not declare Staging service_role identity'
  }
  $httpHeaders = @{ Authorization = ("Bearer " + $key); apikey = $key }
  $key = $null
  $folder = Join-Path $BackupDirectory ('apdb-private-storage-' + (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss-fffffff'))
  if (Test-Path -LiteralPath $folder) { throw 'REFUSED: destination already exists' }
  New-Item -ItemType Directory -Path $folder | Out-Null
  # Restrict the sensitive backup folder to the invoking Windows account.
  $identityUser = [Security.Principal.WindowsIdentity]::GetCurrent().User
  $acl = New-Object Security.AccessControl.DirectorySecurity
  $acl.SetAccessRuleProtection($true,$false)
  $inherit = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
    [Security.AccessControl.InheritanceFlags]::ObjectInherit
  $rule = New-Object Security.AccessControl.FileSystemAccessRule(
    $identityUser,[Security.AccessControl.FileSystemRights]::FullControl,
    $inherit,[Security.AccessControl.PropagationFlags]::None,
    [Security.AccessControl.AccessControlType]::Allow)
  $acl.AddAccessRule($rule)
  [IO.Directory]::SetAccessControl($folder,$acl)
  Write-Output 'PRIVATE_STORAGE_FOLDER_ACL: restricted to current Windows user'
  $evidence = @()
  $index = 0
  foreach ($obj in $objects) {
    $index += 1
    $bucketEncoded = [uri]::EscapeDataString([string]$obj.bucket)
    $pathEncoded = (([string]$obj.name -split '/' | ForEach-Object {
      [uri]::EscapeDataString($_)
    }) -join '/')
    $uri = "https://$projectRef.supabase.co/storage/v1/object/authenticated/$bucketEncoded/$pathEncoded"
    $filename = 'object-' + $index.ToString('0000') + '.bin'
    $out = Join-Path $folder $filename
    try {
      Invoke-WebRequest -Uri $uri -Headers $httpHeaders -Method Get -OutFile $out -UseBasicParsing -MaximumRedirection 0 -ErrorAction Stop | Out-Null
    } catch {
      Write-Output ("STORAGE_DOWNLOAD_FAILED: object index " + $index + " (no object path or token disclosed)")
      throw 'NO_GO: private object download failed; retain partial local folder for analysis'
    }
    if (-not (Test-Path -LiteralPath $out -PathType Leaf)) { throw 'REFUSED: downloaded file absent' }
    $item = Get-Item -LiteralPath $out
    $declaredSize = $null
    if ($null -ne $obj.expected_bytes -and ([string]$obj.expected_bytes) -match '^\d+$') {
      $declaredSize = [int64]$obj.expected_bytes
    }
    if ($null -ne $declaredSize -and $declaredSize -ne $item.Length) {
      throw ("NO_GO: private Storage object " + $index + " size mismatch")
    }
    $evidence += [ordered]@{
      bucket = [string]$obj.bucket
      object_name = [string]$obj.name
      filename = $filename
      bytes = [int64]$item.Length
      sha256 = (Get-FileHash -LiteralPath $out -Algorithm SHA256).Hash
      expected_bytes = $declaredSize
      size_matches = ($null -eq $declaredSize -or $declaredSize -eq $item.Length)
    }
    Write-Output ("PRIVATE_STORAGE_OBJECT_VERIFIED: " + $index + "/2")
  }
  $manifest = [ordered]@{
    project = 'APdB 2027 STAGING ONLY'
    snapshot = 'apdb-staging-20261220-225512.dump'
    source_project = $projectRef
    objects_downloaded = $evidence.Count
    object_manifest = $evidence
    limitations = @('Sensitive object paths are in this LOCAL JSON; never share/upload it',
      'Only metadata/size and local hash checked; source-side file hashes not available',
      'No private Storage restore or auth-negative access test performed')
  }
  $file = Join-Path $folder 'PRIVATE-storage-manifest.json'
  [IO.File]::WriteAllText($file,($manifest | ConvertTo-Json -Depth 8),(New-Object Text.UTF8Encoding($false)))
  Write-Output 'PRIVATE_STORAGE_BACKUP_COMPLETE: 2/2 files, local SHA256 recorded'
  Write-Output "PRIVATE_STORAGE_BACKUP_FOLDER: $folder"
  Write-Output 'RECOVERY_VERDICT: NO_GO until object restore and real JWT/ACL checks'
} finally {
  if ($pointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
  if ($localPassword) { $localPassword.Dispose() }
  if ($stagingKey) { $stagingKey.Dispose() }
  $httpHeaders = $null
  $env:PGPASSWORD = $oldPass
  $env:PGSSLMODE = $oldSsl
}

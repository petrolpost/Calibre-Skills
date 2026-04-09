<#
.SYNOPSIS
Updates book metadata in the Calibre library based on a JSON input object.

.DESCRIPTION
This script takes a JSON string containing book metadata, searches for the corresponding book by ISBN in the Calibre library, and applies the updates. It incorporates conflict detection, an HTTP fallback mode (for when the Calibre GUI is open and locking the database), and a safe write-verify transaction pattern.

.PARAMETER JsonData
A valid JSON string containing the metadata fields. Expected keys: isbn, title, authors, publisher, pubdate, comments, tags.

.EXAMPLE
$json = '{"isbn": "9787516827208", "title": "New Title", "tags": ["Tag1", "Tag2"]}'
.\Update-Meta.ps1 -JsonData $json
#>

param (
    [Parameter(Mandatory=$true)]
    [string]$JsonData,
    [Parameter(Mandatory=$false)]
    [ValidateSet('full', 'lite')]
    [string]$OutputProfile = 'full',
    [Parameter(Mandatory=$false)]
    [ValidateSet('all', 'intent-only')]
    [string]$ReadProfile = 'all',
    [Parameter(Mandatory=$false)]
    [int]$MaxStringPreviewChars = 240
)

$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

trap {
    Write-StructuredResult @{
        status = 'error'
        message = $_.Exception.Message
    }
    exit 1
}

try {
    $meta = $JsonData | ConvertFrom-Json
} catch {
    throw "Invalid JSON data provided: $_"
}

if (-not $meta.isbn) { throw "The provided JSON must contain an 'isbn' field." }

function Write-StructuredResult($value) {
    if ($OutputProfile -eq 'lite') {
        [Console]::Out.WriteLine(($value | ConvertTo-Json -Depth 6 -Compress))
    } else {
        [Console]::Out.WriteLine(($value | ConvertTo-Json -Depth 6))
    }
}

function Truncate-StringForOutput($value) {
    if ($null -eq $value) { return '' }
    $text = Normalize-String $value
    if (-not $text) { return '' }
    if ($OutputProfile -ne 'lite') { return $text }
    if ($MaxStringPreviewChars -le 0) { return $text }
    if ($text.Length -le $MaxStringPreviewChars) { return $text }
    return $text.Substring(0, $MaxStringPreviewChars) + '...'
}

function Select-ReadFields($intendedFieldKeys) {
    if ($ReadProfile -eq 'all') {
        return @('id', 'title', 'authors', 'publisher', 'pubdate', 'comments', 'tags')
    }

    $fields = @('id', 'title')
    foreach ($key in @($intendedFieldKeys)) {
        if ($key -in @('title', 'authors', 'publisher', 'pubdate', 'comments', 'tags')) { $fields += $key }
    }
    return @($fields | Sort-Object -Unique)
}

function Normalize-String($value) {
    if ($null -eq $value) { return '' }
    return $value.ToString().Trim()
}

function Normalize-Authors($value) {
    if ($null -eq $value) { return '' }
    if ($value -is [string]) { return $value.Trim() }
    return (@($value) | ForEach-Object { $_.ToString().Trim() } | Where-Object { $_ } ) -join ' & '
}

function Normalize-Tags($value) {
    if ($null -eq $value) { return @() }
    return @(@($value) | ForEach-Object { $_.ToString().Trim() } | Where-Object { $_ } | Sort-Object -Unique)
}

function Compare-DateValue($actual, $expected) {
    $expectedText = Normalize-String $expected
    if (-not $expectedText) { return [string]::IsNullOrWhiteSpace((Normalize-String $actual)) }
    try {
        $actualDate = [datetimeoffset]::Parse((Normalize-String $actual))
        if ($expectedText -match '^\d{4}-\d{2}$') { return $actualDate.ToString('yyyy-MM') -eq $expectedText }
        if ($expectedText -match '^\d{4}-\d{2}-\d{2}$') { return $actualDate.ToString('yyyy-MM-dd') -eq $expectedText }
    } catch {
    }
    return (Normalize-String $actual) -eq $expectedText
}

function Resolve-SearchIds($lines) {
    return @(
        @($lines) |
        ForEach-Object { $_.ToString().Split(',') } |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -match '^\d+$' }
    )
}

function Invoke-Calibredb($arguments) {
    $output = @(& $db @arguments 2>&1)
    $exitCode = $LASTEXITCODE
    return @{
        output = $output
        exit_code = $exitCode
    }
}

function Test-WebLibraryConnectivity($url) {
    if (-not ($url -match '^http')) { return $false }
    $probeUrl = ([uri]$url).GetLeftPart([System.UriPartial]::Authority) + '/'
    try {
        $null = Invoke-WebRequest -UseBasicParsing $probeUrl -TimeoutSec 3
        return $true
    } catch {
        return $false
    }
}

function Should-TryHttpFallback($details) {
    return $details -match 'calibre-server\.exe|Another Calibre program is running|another calibre program is running|content server'
}

function Get-NormalizedPath($path) {
    return [System.IO.Path]::GetFullPath($path).TrimEnd('\', '/')
}

function Test-PathInWorkspace($workspacePath, $targetPath) {
    $workspace = Get-NormalizedPath $workspacePath
    $target = Get-NormalizedPath $targetPath
    if (-not $target.StartsWith($workspace, [System.StringComparison]::OrdinalIgnoreCase)) { return $false }
    if ($target.Length -eq $workspace.Length) { return $true }
    $separator = $target.Substring($workspace.Length, 1)
    return $separator -eq '\' -or $separator -eq '/'
}

$workspaceRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))
function Resolve-CalibrePath($root, $value) {
    if ([System.IO.Path]::IsPathRooted($value)) { return $value }
    return Join-Path $root $value
}

function Load-CalibreConfigSelection($path) {
    $config = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    $calibreRoot = $config.calibreRoot
    if ([string]::IsNullOrWhiteSpace($calibreRoot) -or -not (Test-Path -LiteralPath $calibreRoot)) {
        throw "Invalid calibreRoot in $path"
    }

    $cliDir = Resolve-CalibrePath $calibreRoot $config.cliPathRel
    if (-not (Test-PathInWorkspace $workspaceRoot $cliDir)) {
        throw "CLI not in workspace for $path"
    }
    if (-not (Test-Path -LiteralPath $cliDir)) {
        throw "CLI dir missing for $path"
    }

    $db = Join-Path $cliDir 'calibredb.exe'
    if (-not (Test-Path -LiteralPath $db)) {
        throw "calibredb.exe not found for $path"
    }

    $directLibraryPath = Resolve-CalibrePath $calibreRoot $config.libraryPathRel
    if (-not (Test-Path -LiteralPath $directLibraryPath)) {
        throw "Library path not found for $path"
    }

    $httpLibraryPath = if ($config.PSObject.Properties.Match('httpLibraryPath').Count -and -not [string]::IsNullOrWhiteSpace($config.httpLibraryPath)) { $config.httpLibraryPath } else { "http://127.0.0.1:8080/#Calibre_Library" }

    return [pscustomobject]@{
        config = $config
        calibreRoot = $calibreRoot
        cliDir = $cliDir
        db = $db
        directLibraryPath = $directLibraryPath
        httpLibraryPath = $httpLibraryPath
    }
}

$primaryConfigPath = Join-Path $workspaceRoot 'calibre-config.json'
$localConfigPath = Join-Path $workspaceRoot 'calibre-config.local.json'

$selection = $null
if (Test-Path -LiteralPath $primaryConfigPath) {
    try { $selection = Load-CalibreConfigSelection -path $primaryConfigPath } catch { }
}
if (-not $selection -and (Test-Path -LiteralPath $localConfigPath)) {
    $selection = Load-CalibreConfigSelection -path $localConfigPath
}
if (-not $selection) {
    throw 'calibre-config.json is invalid and no usable calibre-config.local.json was found.'
}

$config = $selection.config
$calibreRoot = $selection.calibreRoot
$directLibraryPath = $selection.directLibraryPath
$httpLibraryPath = $selection.httpLibraryPath
$libraryPath = $directLibraryPath
$libraryMode = 'direct'
$cliDir = $selection.cliDir
$db = $selection.db
$metadataDbPath = Join-Path $directLibraryPath 'metadata.db'
$env:CALIBRE_CONFIG_DIRECTORY = Join-Path $calibreRoot 'Calibre Settings'

# Conflict pre-check
$conflicts = @(Get-Process calibre, calibredb -ErrorAction SilentlyContinue | Select-Object Id, ProcessName)
if (-not ($libraryPath -match "^http")) {
    $null = Get-Item $metadataDbPath -ErrorAction SilentlyContinue
}

function Resolve-RecordIdByIsbn($isbn) {
    $args = @("--with-library", $libraryPath, "list", "--search", "isbn:$isbn", "--fields", "id,identifiers", "--for-machine")
    $stdout = @(& $db @args 2>$null)
    $jsonText = ($stdout -join "")
    if ([string]::IsNullOrWhiteSpace($jsonText)) {
        $probe = Invoke-Calibredb $args
        if ($probe.exit_code -ne 0) {
            $details = ($probe.output | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n"
            throw $details
        }
        return $null
    }

    $records = $jsonText | ConvertFrom-Json
    if (-not $records) { return $null }

    $matches = @($records | Where-Object { $_.identifiers -and $_.identifiers.isbn -eq $isbn })
    if (-not $matches -or $matches.Count -eq 0) { return $null }
    if ($matches.Count -gt 1) { throw "Multiple records matched the same ISBN: $isbn" }
    return $matches[0].id.ToString()
}

$recordId = $null
try {
    $recordId = Resolve-RecordIdByIsbn $meta.isbn
} catch {
    $details = $_.Exception.Message
    if (Should-TryHttpFallback $details) {
        if (Test-WebLibraryConnectivity $httpLibraryPath) {
            $libraryPath = $httpLibraryPath
            $libraryMode = 'http-fallback'
            $recordId = Resolve-RecordIdByIsbn $meta.isbn
        } else {
            Start-Sleep -Milliseconds 800
            $null = Get-Item $metadataDbPath -ErrorAction SilentlyContinue
            $libraryPath = $directLibraryPath
            $libraryMode = 'direct'
            $recordId = Resolve-RecordIdByIsbn $meta.isbn
        }
    } else {
        throw "Direct library search failed for ISBN $($meta.isbn): $details"
    }
}

if (-not $recordId) {
    if ($libraryPath -match "^http") { throw "Target ISBN not found or HTTP fallback is unavailable: $($meta.isbn)" }
    throw "Target ISBN not found in library: $($meta.isbn)"
}

if (-not ($libraryPath -match "^http")) {
    $null = Get-Item $metadataDbPath -ErrorAction SilentlyContinue
}

function Read-BookMachine($query, $fields) {
    $fieldsCsv = (@($fields) -join ',')
    $command = Invoke-Calibredb @("--with-library", $libraryPath, "list", "--search", $query, "--fields", $fieldsCsv, "--for-machine")
    if ($command.exit_code -ne 0) {
        $details = ($command.output | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n"
        throw "Machine-readable read failed for query [$query]: $details"
    }
    $json = ($command.output) -join ""
    if (-not [string]::IsNullOrWhiteSpace($json)) { return ($json | ConvertFrom-Json) }
    return $null
}

$intendedFields = @{}
if ($meta.PSObject.Properties.Match('title').Count) { $intendedFields.title = Normalize-String $meta.title }
if ($meta.PSObject.Properties.Match('authors').Count) { $intendedFields.authors = Normalize-Authors $meta.authors }
if ($meta.PSObject.Properties.Match('publisher').Count) { $intendedFields.publisher = Normalize-String $meta.publisher }
if ($meta.PSObject.Properties.Match('pubdate').Count) { $intendedFields.pubdate = Normalize-String $meta.pubdate }
if ($meta.PSObject.Properties.Match('comments').Count) { $intendedFields.comments = Normalize-String $meta.comments }
if ($meta.PSObject.Properties.Match('tags').Count) { $intendedFields.tags = Normalize-Tags $meta.tags }

$readFields = Select-ReadFields $intendedFields.Keys

$records = $null
for ($attempt = 1; $attempt -le 2; $attempt++) {
    try {
        $records = Read-BookMachine "id:$recordId" $readFields
        if ($records) { break }
    } catch {
        if ($attempt -eq 2) { break }
        Start-Sleep -Milliseconds 800
        if (-not ($libraryPath -match "^http")) {
            $null = Get-Item $metadataDbPath -ErrorAction SilentlyContinue
        }
    }
}

if (-not $records) { throw "Failed to read snapshot for ID: $recordId" }
$snapshot = $records[0]

$mismatches = @()
foreach ($field in $intendedFields.Keys) {
    switch ($field) {
        'authors' {
            if ((Normalize-Authors $snapshot.authors) -ne $intendedFields[$field]) { $mismatches += $field }
        }
        'tags' {
            if ((@(Normalize-Tags $snapshot.tags) -join '|') -ne (@($intendedFields[$field]) -join '|')) { $mismatches += $field }
        }
        'pubdate' {
            if (-not (Compare-DateValue $snapshot.pubdate $intendedFields[$field])) { $mismatches += $field }
        }
        default {
            if ((Normalize-String $snapshot.$field) -ne $intendedFields[$field]) { $mismatches += $field }
        }
    }
}

if ($mismatches.Count -eq 0) {
    $noOpResult = @{
        status = 'no-op'
        library_mode = $libraryMode
        record_id = $recordId
        snapshot = $snapshot
        intended_state = $meta
        final_state = $snapshot
        verified_fields = @($intendedFields.Keys)
    }
    if ($OutputProfile -eq 'lite') {
        if ($noOpResult.snapshot -and $noOpResult.snapshot.PSObject.Properties.Match('comments').Count) { $noOpResult.snapshot.comments = Truncate-StringForOutput $noOpResult.snapshot.comments }
        if ($noOpResult.final_state -and $noOpResult.final_state.PSObject.Properties.Match('comments').Count) { $noOpResult.final_state.comments = Truncate-StringForOutput $noOpResult.final_state.comments }
        if ($noOpResult.intended_state -and $noOpResult.intended_state.PSObject.Properties.Match('comments').Count) { $noOpResult.intended_state.comments = Truncate-StringForOutput $noOpResult.intended_state.comments }
    }
    Write-StructuredResult $noOpResult
    exit 0
}

$argsList = @("--with-library", $libraryPath, "set_metadata", $recordId)

if ($meta.PSObject.Properties.Match('title').Count) { $argsList += "--field"; $argsList += "title:$($meta.title)" }
if ($meta.PSObject.Properties.Match('authors').Count) { $argsList += "--field"; $argsList += "authors:$($meta.authors -join ' & ')" }
if ($meta.PSObject.Properties.Match('publisher').Count) { $argsList += "--field"; $argsList += "publisher:$($meta.publisher)" }
if ($meta.PSObject.Properties.Match('pubdate').Count) { $argsList += "--field"; $argsList += "pubdate:$($meta.pubdate)" }
if ($meta.PSObject.Properties.Match('comments').Count) { $argsList += "--field"; $argsList += "comments:$($meta.comments)" }
if ($meta.PSObject.Properties.Match('tags').Count) { $argsList += "--field"; $argsList += "tags:$($meta.tags -join ', ')" }

$mutateCommand = Invoke-Calibredb $argsList
if ($mutateCommand.exit_code -ne 0) {
    $mutateDetails = ($mutateCommand.output | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n"
    throw "Metadata update failed for ID ${recordId}: $mutateDetails"
}

$verifiedRecords = $null
for ($attempt = 1; $attempt -le 2; $attempt++) {
    try {
        $verifiedRecords = Read-BookMachine "id:$recordId" $readFields
        if ($verifiedRecords) { break }
    } catch {
        if ($attempt -eq 2) { break }
        Start-Sleep -Milliseconds 800
        if (-not ($libraryPath -match "^http")) {
            $null = Get-Item $metadataDbPath -ErrorAction SilentlyContinue
        }
    }
}

if (-not $verifiedRecords) { throw "Failed to verify final state for ID: $recordId" }
$verified = $verifiedRecords[0]

$verificationFailures = @()
foreach ($field in $intendedFields.Keys) {
    switch ($field) {
        'authors' {
            if ((Normalize-Authors $verified.authors) -ne $intendedFields[$field]) { $verificationFailures += $field }
        }
        'tags' {
            if ((@(Normalize-Tags $verified.tags) -join '|') -ne (@($intendedFields[$field]) -join '|')) { $verificationFailures += $field }
        }
        'pubdate' {
            if (-not (Compare-DateValue $verified.pubdate $intendedFields[$field])) { $verificationFailures += $field }
        }
        default {
            if ((Normalize-String $verified.$field) -ne $intendedFields[$field]) { $verificationFailures += $field }
        }
    }
}

$result = @{
    status = if ($verificationFailures.Count -eq 0) { 'success' } else { 'verification_failed' }
    library_mode = $libraryMode
    record_id = $recordId
    preflight_conflicts = $conflicts
    mutate_exit_code = $mutateCommand.exit_code
    snapshot = $snapshot
    intended_state = $meta
    final_state = $verified
    verified_fields = @($intendedFields.Keys | Where-Object { $_ -notin $verificationFailures })
    failed_fields = $verificationFailures
}

if ($OutputProfile -eq 'lite') {
    if ($result.snapshot -and $result.snapshot.PSObject.Properties.Match('comments').Count) { $result.snapshot.comments = Truncate-StringForOutput $result.snapshot.comments }
    if ($result.final_state -and $result.final_state.PSObject.Properties.Match('comments').Count) { $result.final_state.comments = Truncate-StringForOutput $result.final_state.comments }
    if ($result.intended_state -and $result.intended_state.PSObject.Properties.Match('comments').Count) { $result.intended_state.comments = Truncate-StringForOutput $result.intended_state.comments }
}

Write-StructuredResult $result
if ($verificationFailures.Count -gt 0) { exit 4 }

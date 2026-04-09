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
    [string]$JsonData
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
    [Console]::Out.WriteLine(($value | ConvertTo-Json -Depth 6))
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
    return $details -match '内容服务器|calibre-server\.exe|Another Calibre program is running|another calibre program is running|content server'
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
$configPath = Join-Path $workspaceRoot 'calibre-config.json'
if (-not (Test-Path $configPath)) { throw 'calibre-config.json not found' }
$config = Get-Content $configPath -Raw | ConvertFrom-Json
$calibreRoot = $config.calibreRoot

function Resolve-CalibrePath($root, $value) {
    if ([System.IO.Path]::IsPathRooted($value)) { return $value }
    return Join-Path $root $value
}
$directLibraryPath = Resolve-CalibrePath $calibreRoot $config.libraryPathRel
$httpLibraryPath = if ($config.PSObject.Properties.Match('httpLibraryPath').Count -and -not [string]::IsNullOrWhiteSpace($config.httpLibraryPath)) { $config.httpLibraryPath } else { "http://127.0.0.1:8080/#Calibre_Library" }
$libraryPath = $directLibraryPath
$libraryMode = 'direct'
$cliDir = Resolve-CalibrePath $calibreRoot $config.cliPathRel
if (-not (Test-PathInWorkspace $workspaceRoot $cliDir)) {
    throw "安全风险提示：发现 Calibre CLI 不在当前项目 (Trae 沙箱) 目录内。请将 Calibre 便携版放置在项目内的一个文件夹中，否则会引发安全风险并被沙箱拦截执行。"
}
$db = Join-Path $cliDir 'calibredb.exe'
$metadataDbPath = Join-Path $directLibraryPath 'metadata.db'
$env:CALIBRE_CONFIG_DIRECTORY = Join-Path $calibreRoot 'Calibre Settings'

# Conflict pre-check
$conflicts = @(Get-Process calibre, calibredb -ErrorAction SilentlyContinue | Select-Object Id, ProcessName)
if (-not ($libraryPath -match "^http")) {
    $null = Get-Item $metadataDbPath -ErrorAction SilentlyContinue
}

$searchCommand = Invoke-Calibredb @("--with-library", $libraryPath, "search", "isbn:$($meta.isbn)")
$searchIds = @()
if ($searchCommand.exit_code -eq 0) {
    $searchIds = Resolve-SearchIds $searchCommand.output
} else {
    $details = ($searchCommand.output | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n"
    if (Should-TryHttpFallback $details) {
        if (Test-WebLibraryConnectivity $httpLibraryPath) {
            $libraryPath = $httpLibraryPath
            $libraryMode = 'http-fallback'
            $searchCommand = Invoke-Calibredb @("--with-library", $libraryPath, "search", "isbn:$($meta.isbn)")
            if ($searchCommand.exit_code -ne 0) {
                $httpDetails = ($searchCommand.output | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n"
                throw "HTTP fallback search failed for ISBN $($meta.isbn): $httpDetails"
            }
            $searchIds = Resolve-SearchIds $searchCommand.output
        } else {
            Start-Sleep -Milliseconds 800
            $null = Get-Item $metadataDbPath -ErrorAction SilentlyContinue
            $retryCommand = Invoke-Calibredb @("--with-library", $directLibraryPath, "search", "isbn:$($meta.isbn)")
            if ($retryCommand.exit_code -ne 0) {
                $retryDetails = ($retryCommand.output | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n"
                throw "Direct library search failed for ISBN $($meta.isbn) after web probe was unavailable: $retryDetails"
            }
            $searchIds = Resolve-SearchIds $retryCommand.output
        }
    } else {
        throw "Direct library search failed for ISBN $($meta.isbn): $details"
    }
}
if (-not $searchIds -or $searchIds.Count -eq 0) {
    if ($libraryPath -match "^http") { throw "Target ISBN not found or HTTP fallback is unavailable: $($meta.isbn)" }
    throw "Target ISBN not found in library: $($meta.isbn)"
}
$recordId = $searchIds[0]

if (-not ($libraryPath -match "^http")) {
    $null = Get-Item $metadataDbPath -ErrorAction SilentlyContinue
}

function Read-BookMachine($query) {
    $command = Invoke-Calibredb @("--with-library", $libraryPath, "list", "--search", $query, "--fields", "id,title,authors,publisher,pubdate,comments,tags", "--for-machine")
    if ($command.exit_code -ne 0) {
        $details = ($command.output | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join "`n"
        throw "Machine-readable read failed for query [$query]: $details"
    }
    $json = ($command.output) -join ""
    if (-not [string]::IsNullOrWhiteSpace($json)) { return ($json | ConvertFrom-Json) }
    return $null
}

$records = $null
for ($attempt = 1; $attempt -le 2; $attempt++) {
    try {
        $records = Read-BookMachine "id:$recordId"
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

$intendedFields = @{}
if ($meta.PSObject.Properties.Match('title').Count) { $intendedFields.title = Normalize-String $meta.title }
if ($meta.PSObject.Properties.Match('authors').Count) { $intendedFields.authors = Normalize-Authors $meta.authors }
if ($meta.PSObject.Properties.Match('publisher').Count) { $intendedFields.publisher = Normalize-String $meta.publisher }
if ($meta.PSObject.Properties.Match('pubdate').Count) { $intendedFields.pubdate = Normalize-String $meta.pubdate }
if ($meta.PSObject.Properties.Match('comments').Count) { $intendedFields.comments = Normalize-String $meta.comments }
if ($meta.PSObject.Properties.Match('tags').Count) { $intendedFields.tags = Normalize-Tags $meta.tags }

$mismatches = @()
foreach ($field in $intendedFields.Keys) {
    switch ($field) {
        'authors' {
            if ((Normalize-Authors $snapshot.authors) -ne $intendedFields[$field]) { $mismatches += $field }
        }
        'tags' {
            if (@(Normalize-Tags $snapshot.tags) -join '|' -ne @($intendedFields[$field]) -join '|') { $mismatches += $field }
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
    Write-StructuredResult @{
        status = 'no-op'
        library_mode = $libraryMode
        record_id = $recordId
        snapshot = $snapshot
        intended_state = $meta
        final_state = $snapshot
        verified_fields = @($intendedFields.Keys)
    }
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
        $verifiedRecords = Read-BookMachine "id:$recordId"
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
            if (@(Normalize-Tags $verified.tags) -join '|' -ne @($intendedFields[$field]) -join '|') { $verificationFailures += $field }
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

Write-StructuredResult $result
if ($verificationFailures.Count -gt 0) { exit 4 }

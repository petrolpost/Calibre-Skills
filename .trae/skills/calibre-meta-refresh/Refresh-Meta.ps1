param (
    [Parameter(Mandatory=$true)]
    [string]$ISBN,
    [Parameter(Mandatory=$false)]
    [ValidateSet('full', 'lite')]
    [string]$OutputProfile = 'full',
    [Parameter(Mandatory=$false)]
    [ValidateSet('all', 'intent-only')]
    [string]$ReadProfile = 'intent-only',
    [Parameter(Mandatory=$false)]
    [int]$DiagnosticsMaxLines = 40
)

$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

function Write-StructuredResult($value) {
    if ($OutputProfile -eq 'lite') {
        [Console]::Out.WriteLine(($value | ConvertTo-Json -Depth 10 -Compress))
    } else {
        [Console]::Out.WriteLine(($value | ConvertTo-Json -Depth 10))
    }
}

function Invoke-PowerShellCapture($commandText) {
    $exe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $output = @(& $exe -NoProfile -ExecutionPolicy Bypass -Command $commandText 2>&1)
    $exitCode = $LASTEXITCODE
    return @{
        output = $output
        exit_code = $exitCode
    }
}

function Resolve-CalibrePath($root, $value) {
    if ([string]::IsNullOrWhiteSpace($value)) { return $null }
    if ([System.IO.Path]::IsPathRooted($value)) { return $value }
    return Join-Path $root $value
}

function Resolve-SearchIds($lines) {
    return @(
        @($lines) |
        ForEach-Object { $_.ToString().Split(',') } |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ -match '^\d+$' }
    )
}

function Read-CalibreConfig($workspaceRoot) {
    $primary = Join-Path $workspaceRoot 'calibre-config.json'
    $local = Join-Path $workspaceRoot 'calibre-config.local.json'

    $paths = @()
    if (Test-Path $primary) { $paths += $primary }
    if (Test-Path $local) { $paths += $local }
    if ($paths.Count -eq 0) { throw 'No calibre-config.json or calibre-config.local.json found in workspace root.' }

    $lastError = $null
    foreach ($path in $paths) {
        try {
            $cfg = Get-Content $path -Raw | ConvertFrom-Json
            if (-not $cfg.calibreRoot) { throw "Missing calibreRoot in config: $path" }

            $calibreRoot = $cfg.calibreRoot
            $cliDir = Resolve-CalibrePath $calibreRoot $cfg.cliPathRel
            $libraryPath = Resolve-CalibrePath $calibreRoot $cfg.libraryPathRel
            $db = if ($cliDir) { Join-Path $cliDir 'calibredb.exe' } else { $null }

            if (-not (Test-Path $calibreRoot)) { throw "Invalid calibreRoot: $calibreRoot" }
            if (-not $db -or -not (Test-Path $db)) { throw "calibredb.exe not found: $db" }
            if (-not $libraryPath -or -not (Test-Path $libraryPath)) { throw "Invalid library path: $libraryPath" }

            return @{
                config_path = $path
                calibre_root = $calibreRoot
                cli_dir = $cliDir
                library_path = $libraryPath
                db = $db
            }
        } catch {
            $lastError = $_.Exception.Message
        }
    }

    throw "Failed to load a valid Calibre config. Last error: $lastError"
}

function Normalize-String($value) {
    if ($null -eq $value) { return '' }
    return $value.ToString().Trim()
}

function Normalize-Tags($value) {
    if ($null -eq $value) { return @() }
    return @(@($value) | ForEach-Object { Normalize-String $_ } | Where-Object { $_ } | Sort-Object -Unique)
}

function Normalize-AuthorsForUpdate($value) {
    if ($null -eq $value) { return @() }
    $authors = @(@($value) | ForEach-Object { Normalize-String $_ } | Where-Object { $_ -and $_ -ne '未知' } | Sort-Object -Unique)
    return $authors
}

function Normalize-PubDateForUpdate($value) {
    $text = Normalize-String $value
    if (-not $text) { return '' }
    try {
        $dt = [datetimeoffset]::Parse($text)
        return $dt.ToString('yyyy-MM-dd')
    } catch {
        return $text
    }
}

try {
    $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $workspaceRoot = Resolve-Path (Join-Path $scriptDir '..\..\..')
    $cfg = Read-CalibreConfig $workspaceRoot

    $env:CALIBRE_CONFIG_DIRECTORY = Join-Path $cfg.calibre_root 'Calibre Settings'

    $idsRaw = @(& $cfg.db --with-library $cfg.library_path search "isbn:$ISBN" 2>$null)
    $recordIds = Resolve-SearchIds $idsRaw
    if ($recordIds.Count -eq 0) {
        Write-StructuredResult @{
            status = 'not_found'
            isbn = $ISBN
        }
        exit 2
    }

    $fetcher = Join-Path $workspaceRoot '.trae\skills\calibre-isbn-fetcher\Fetch-Meta.ps1'
    $isbnEsc = $ISBN.Replace("'", "''")
    $fetchCmd = Invoke-PowerShellCapture ("& '$fetcher' -ISBN '$isbnEsc' -DiagnosticsMaxLines $DiagnosticsMaxLines")
    $fetchText = ($fetchCmd.output -join "`n")

    $fetchResult = $null
    try {
        $fetchResult = $fetchText | ConvertFrom-Json
    } catch {
        $fetchResult = @{
            status = 'error'
            message = 'Failed to parse Fetch-Meta.ps1 JSON output.'
        }
    }

    $updateMeta = [ordered]@{ isbn = $ISBN }
    if ($fetchResult -and $fetchResult.data) {
        $title = Normalize-String $fetchResult.data.title
        if ($title) { $updateMeta.title = $title }

        $authors = Normalize-AuthorsForUpdate $fetchResult.data.authors
        if ($authors.Count -gt 0) { $updateMeta.authors = $authors }

        $publisher = Normalize-String $fetchResult.data.publisher
        if ($publisher) { $updateMeta.publisher = $publisher }

        $pubdate = Normalize-PubDateForUpdate $fetchResult.data.pubdate
        if ($pubdate) { $updateMeta.pubdate = $pubdate }

        $comments = Normalize-String $fetchResult.data.raw_comments
        if ($comments) { $updateMeta.comments = $comments }

        $tags = Normalize-Tags $fetchResult.data.raw_tags
        if ($tags.Count -gt 0) { $updateMeta.tags = $tags }
    }

    $updater = Join-Path $workspaceRoot '.trae\skills\calibre-json-updater\Update-Meta.ps1'
    $jsonData = $updateMeta | ConvertTo-Json -Depth 10 -Compress
    $tempJsonPath = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($tempJsonPath, $jsonData, [System.Text.Encoding]::UTF8)
        $tempJsonEsc = $tempJsonPath.Replace("'", "''")
        $updateCmd = Invoke-PowerShellCapture ("& '$updater' -JsonData (Get-Content -LiteralPath '$tempJsonEsc' -Raw) -OutputProfile '$OutputProfile' -ReadProfile '$ReadProfile'")
    } finally {
        Remove-Item -LiteralPath $tempJsonPath -Force -ErrorAction SilentlyContinue
    }
    $updateText = ($updateCmd.output -join "`n")
    $updateResult = $null
    try {
        $updateResult = $updateText | ConvertFrom-Json
    } catch {
        $updateResult = @{
            status = 'error'
            message = 'Failed to parse Update-Meta.ps1 JSON output.'
        }
    }

    $updateJsonPayload = $updateMeta
    if ($OutputProfile -eq 'lite') {
        $updateJsonPayload = [ordered]@{}
        foreach ($key in $updateMeta.Keys) {
            if ($key -eq 'comments') { continue }
            $updateJsonPayload[$key] = $updateMeta[$key]
        }
        if ($updateMeta.Contains('comments')) {
            $updateJsonPayload['comments_len'] = (Normalize-String $updateMeta.comments).Length
        }
    }

    $fetchPayload = $fetchResult
    if ($OutputProfile -eq 'lite' -and $fetchResult -and $fetchResult.data) {
        $rawComments = Normalize-String $fetchResult.data.raw_comments
        $rawTags = $fetchResult.data.raw_tags
        $fetchPayload = @{
            status = $fetchResult.status
            fetch_status = $fetchResult.fetch_status
            requires_confirmation = $fetchResult.requires_confirmation
            diagnostics = $fetchResult.diagnostics
            data = @{
                isbn = $ISBN
                title = $fetchResult.data.title
                authors = $fetchResult.data.authors
                publisher = $fetchResult.data.publisher
                pubdate = $fetchResult.data.pubdate
                raw_comments_len = if ($rawComments) { $rawComments.Length } else { 0 }
                raw_tags_count = if ($rawTags) { @($rawTags).Count } else { 0 }
            }
        }
    }

    Write-StructuredResult @{
        status = 'ok'
        isbn = $ISBN
        record_ids = $recordIds
        update_json = $updateJsonPayload
        fetch = $fetchPayload
        update = $updateResult
    }
} catch {
    Write-StructuredResult @{
        status = 'error'
        isbn = $ISBN
        message = $_.Exception.Message
    }
    exit 1
}


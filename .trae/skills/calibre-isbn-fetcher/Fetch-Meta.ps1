<#
.SYNOPSIS
Fetch book metadata from the web by ISBN.

.DESCRIPTION
This script uses Calibre's fetch-ebook-metadata tool to search the internet for book metadata based on the provided ISBN.
It parses the generated OPF file and outputs a JSON object containing raw metadata.
If the fetch fails, it outputs an empty metadata template as a fallback for AI generation.

.PARAMETER ISBN
The 10 or 13 digit ISBN string of the book you want to fetch.

.EXAMPLE
.\Fetch-Meta.ps1 -ISBN "9787516827208"
#>

param (
    [Parameter(Mandatory=$true)]
    [string]$ISBN,
    [Parameter(Mandatory=$false)]
    [int]$DiagnosticsMaxLines = 80
)

$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

function Write-StructuredResult($value) {
    [Console]::Out.WriteLine(($value | ConvertTo-Json -Depth 6))
}

$workspaceRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))
function Resolve-CalibrePath($root, $value) {
    if ([System.IO.Path]::IsPathRooted($value)) { return $value }
    return Join-Path $root $value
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

function Load-CalibreConfigSelection($path) {
    try {
        $config = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    } catch {
        throw "加载配置失败 $path：$($_.Exception.Message)"
    }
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

    $fetch = Join-Path $cliDir 'fetch-ebook-metadata.exe'
    if (-not (Test-Path -LiteralPath $fetch)) {
        throw "fetch-ebook-metadata.exe not found for $path"
    }

    return [pscustomobject]@{
        config = $config
        calibreRoot = $calibreRoot
        cliDir = $cliDir
        fetch = $fetch
    }
}

$primaryConfigPath = Join-Path $workspaceRoot 'calibre-config.json'
$localConfigPath = Join-Path $workspaceRoot 'calibre-config.local.json'

$selection = $null
if (Test-Path -LiteralPath $primaryConfigPath) {
    try { $selection = Load-CalibreConfigSelection -path $primaryConfigPath } catch { $primaryConfigError = $_.Exception.Message }
}
if (-not $selection -and (Test-Path -LiteralPath $localConfigPath)) {
    try { $selection = Load-CalibreConfigSelection -path $localConfigPath } catch { $localConfigError = $_.Exception.Message }
}
if (-not $selection) {
    $details = @()
    if ($primaryConfigError) { $details += "calibre-config.json：$primaryConfigError" }
    if ($localConfigError) { $details += "calibre-config.local.json：$localConfigError" }
    if ($details.Count -gt 0) { throw ("配置加载失败：`n- " + ($details -join "`n- ")) }
    throw 'calibre-config.json is invalid and no usable calibre-config.local.json was found.'
}

$calibreRoot = $selection.calibreRoot
$cliDir = $selection.cliDir
$fetch = $selection.fetch
$env:CALIBRE_CONFIG_DIRECTORY = Join-Path $calibreRoot 'Calibre Settings'

$tempDir = Join-Path $workspaceRoot '.trae/scripts/temp'
if (-not (Test-Path $tempDir)) { New-Item -ItemType Directory -Path $tempDir | Out-Null }
$tempOpf = Join-Path $tempDir "meta_$ISBN.opf"

$fetchOutputLines = @(& $fetch --isbn $ISBN --opf 2>&1)
$fetchOutput = @($fetchOutputLines | ForEach-Object { $_.ToString() })
$joined = $fetchOutput -join "`n"
$xmlStart = $joined.IndexOf("<?xml")
$xmlEnd = $joined.LastIndexOf("</package>")
if ($xmlStart -ge 0 -and $xmlEnd -ge 0 -and $xmlEnd -gt $xmlStart) {
    $xmlText = $joined.Substring($xmlStart, ($xmlEnd - $xmlStart) + "</package>".Length)
    Set-Content -LiteralPath $tempOpf -Value $xmlText -Encoding UTF8
}

$data = [ordered]@{
    isbn = $ISBN
    title = $null
    authors = @()
    publisher = $null
    pubdate = $null
    raw_comments = $null
    raw_tags = @()
}

$result = [ordered]@{
    status = 'fallback'
    fetch_status = 'fetch_failed'
    requires_confirmation = @('title', 'authors', 'publisher', 'pubdate')
    diagnostics = @()
    data = $data
}

if (Test-Path $tempOpf) {
    [xml]$opf = Get-Content $tempOpf -Raw
    $ns = @{
        dc = "http://purl.org/dc/elements/1.1/"
        opf = "http://www.idpf.org/2007/opf"
    }

    function Get-NodeText($xpath) {
        $nodes = Select-Xml -Xml $opf -XPath $xpath -Namespace $ns
        if (-not $nodes) { return $null }
        $values = $nodes | ForEach-Object { $_.Node.InnerText }
        return $values
    }

    $data.title = (Get-NodeText "//dc:title") | Select-Object -First 1
    $data.authors = @(Get-NodeText "//dc:creator")
    $data.publisher = (Get-NodeText "//dc:publisher") | Select-Object -First 1
    $data.pubdate = (Get-NodeText "//dc:date") | Select-Object -First 1
    $data.raw_comments = (Get-NodeText "//dc:description") | Select-Object -First 1
    $data.raw_tags = @(Get-NodeText "//dc:subject")
    $result.status = 'success'
    $result.fetch_status = 'fetched'
    $result.requires_confirmation = @()
} else {
    $diagnostics = @($fetchOutput | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($DiagnosticsMaxLines -gt 0 -and $diagnostics.Count -gt $DiagnosticsMaxLines) {
        $result.diagnostics = @($diagnostics | Select-Object -First $DiagnosticsMaxLines)
    } else {
        $result.diagnostics = $diagnostics
    }
}

Write-StructuredResult $result

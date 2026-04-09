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
    [string]$ISBN
)

$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

function Write-StructuredResult($value) {
    [Console]::Out.WriteLine(($value | ConvertTo-Json -Depth 6))
}

$workspaceRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..\..'))
$configPath = Join-Path $workspaceRoot 'calibre-config.json'
if (-not (Test-Path $configPath)) { throw 'calibre-config.json not found in workspace root' }
$config = Get-Content $configPath -Raw | ConvertFrom-Json
$calibreRoot = $config.calibreRoot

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

$cliDir = Resolve-CalibrePath $calibreRoot $config.cliPathRel
if (-not (Test-PathInWorkspace $workspaceRoot $cliDir)) {
    throw "安全风险提示：发现 Calibre CLI 不在当前项目 (Trae 沙箱) 目录内。请将 Calibre 便携版放置在项目内的一个文件夹中，否则会引发安全风险并被沙箱拦截执行。"
}
$fetch = Join-Path $cliDir 'fetch-ebook-metadata.exe'
$env:CALIBRE_CONFIG_DIRECTORY = Join-Path $calibreRoot 'Calibre Settings'

$tempDir = Join-Path $workspaceRoot '.trae/scripts/temp'
if (-not (Test-Path $tempDir)) { New-Item -ItemType Directory -Path $tempDir | Out-Null }
$tempOpf = Join-Path $tempDir "meta_$ISBN.opf"

$fetchOutput = & $fetch -i "isbn:$ISBN" -o $tempOpf 2>&1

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
    $result.diagnostics = @($fetchOutput | ForEach-Object { $_.ToString() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
}

Write-StructuredResult $result

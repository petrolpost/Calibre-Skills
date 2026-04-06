---
name: "calibre-metadata"
description: "Reads, edits, and fetches ebook metadata with Calibre CLI. Invoke when user asks to inspect metadata, write OPF or cover data, or enrich books from online sources."
---

# Calibre Metadata

Use this skill for metadata inspection, metadata editing, cover extraction, and online metadata lookup. Think in terms of file state, requested fields, source of truth, and verified read-back.

## When to invoke

- Prefer invoking `calibre` first for general Calibre requests
- User wants to read title, authors, identifiers, tags, language, series, publisher, or comments from a book file
- User wants to update metadata fields in EPUB, MOBI, AZW3, PDF, DOCX, or other supported formats
- User wants to export metadata to OPF or import metadata from OPF
- User wants to fetch metadata and covers from online sources using title, author, ISBN, or identifiers
- Invoke this skill directly when the task is clearly metadata-focused and `CALIBRE_ROOT` is already known

## Path convention

- Locate the `calibre-config.json` file in the workspace root
- Read `calibreRoot` and `cliPathRel` from this config
- **Validation**: If `calibre-config.json` is missing or contains invalid paths, first try deterministic recovery from the portable workspace layout or `calibre-config.json.bk`; invoke `calibre-setup` only if those recovery paths still fail
- Prefer `cliPathRel` relative to `calibreRoot`, but allow it to be absolute when the binaries live outside the portable root
- Reuse the shared bootstrap template from `calibre/SKILL.md` instead of rebuilding path-resolution logic ad hoc
- If this skill was reached through the `calibre` router, reuse the router's validated environment and do not prompt for setup again in the same task
- If the workspace already contains a valid portable Calibre layout, regenerate `calibre-config.json` directly instead of surfacing setup UI
- If `calibre-config.json.bk` exists and validates cleanly, restore it before attempting UI recovery

## Available tools

- `Calibre\ebook-meta.exe`
- `Calibre\fetch-ebook-metadata.exe`

## Default workflow

1. Read the current file metadata and establish the baseline state
2. Identify which fields are the source of truth: local file, user-provided values, or remote lookup
3. If enrichment is needed, fetch candidate metadata without assuming it should all be applied
4. Apply only the requested or validated fields to the file
5. Re-read the file metadata and report the verified final state

## First-principles model

- The ebook file is the stateful object
- Metadata fields are state, not presentation
- Remote providers are evidence sources, not authorities
- A metadata edit is a state transition on a known file
- A metadata task is complete only after reading back the changed fields

## Agent rules

- Prefer reading existing metadata before writing anything
- Resolve `CALIBRE_ROOT` once per task and reuse it across all subcommands
- If path discovery has not happened yet or the request mixes conversion or library concerns, route through `calibre` first
- If the router already repaired the config, treat a second setup prompt as a bug and re-read the config instead
- Use OPF export/import when many fields must be reviewed, transformed, or applied together
- Treat remote metadata as suggestive data, not guaranteed truth
- Do not overwrite local identifiers, comments, tags, or publisher unless the user asks for it or the fetched value has been explicitly chosen
- Resolve the requested field set before writing; do not perform broad metadata rewrites for a narrow request
- When editing author lists, use `&` between authors because that is the CLI convention
- After changing authors, title, series, tags, language, or publisher, read back the same fields to verify the final state
- If the user asks for a cover only, use cover extraction or cover download without rewriting unrelated fields
- Prefer field-level updates for small targeted changes and OPF-based workflows for complex multi-field edits

## Decision process

- If the user asks to inspect metadata, read only the file and summarize the requested fields
- If the user asks to change one or two fields, perform targeted field updates and then verify those fields
- If the user asks to reconcile many fields, export to OPF, review the intended state, then import or apply the agreed values
- If the user asks to enrich from online sources, fetch candidate metadata first and treat the result as a proposal
- If the request mixes cover download and metadata editing, keep the requested cover operation separate from unrelated field changes

## Quick reference

### Bootstrap

```powershell
$configPath = Join-Path $PWD 'calibre-config.json'
$config = Get-Content $configPath | ConvertFrom-Json
$calibreRoot = $config.calibreRoot
function Resolve-CalibrePath($root, $value) {
    if ([System.IO.Path]::IsPathRooted($value)) { return $value }
    return Join-Path $root $value
}
$cliDir = Resolve-CalibrePath $calibreRoot $config.cliPathRel
$env:CALIBRE_CONFIG_DIRECTORY = Join-Path $calibreRoot 'Calibre Settings'
$meta = Join-Path $cliDir 'ebook-meta.exe'
$fetch = Join-Path $cliDir 'fetch-ebook-metadata.exe'
```

### Inspect and write

```powershell
& $meta 'C:\Books\sample.epub'
```

```powershell
& $meta 'C:\Books\sample.epub' --title 'New Title' --authors 'Author One & Author Two'
```

```powershell
& $meta 'C:\Books\sample.epub' --to-opf 'C:\Books\sample.opf'
```

### Remote lookup

```powershell
& $fetch --isbn 9781234567890 --opf
```

```powershell
& $fetch --title 'Example Book' --authors 'Example Author' --cover 'C:\Books\cover.jpg'
```

## Notes

- `ebook-meta.exe --help` and `fetch-ebook-metadata.exe --help` are available and working in this workspace
- `fetch-ebook-metadata.exe` supports multiple metadata providers; use plugin filtering only when the user needs a specific source
- For bulk metadata work across a managed library, use the library-oriented skill instead of operating on files one by one
- The stable pattern is inspect, decide source of truth, write narrowly, then read back to verify

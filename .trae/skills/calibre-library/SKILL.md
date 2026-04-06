---
name: "calibre-library"
description: "Manages the Calibre library with calibredb. Invoke when user asks to list, search, add, remove, export, or inspect books in the Calibre library database."
---

# Calibre Library

Use this skill for database-backed library operations instead of single-file edits. Think in terms of records, identifiers, state transitions, and verified read-back.

## When to invoke

- Prefer invoking `calibre` first for general Calibre requests
- User wants to list books in the Calibre library
- User wants to find one or more books by author, title, tag, series, identifier, or free-text keyword
- User wants to search by title, author, tags, series, identifiers, or formats
- User wants to add or remove books or formats
- User wants to export books or inspect book records stored in the library
- User wants to operate on the managed library rather than loose ebook files
- Invoke this skill directly when the task is clearly library-focused and `CALIBRE_ROOT` is already known

## Path convention

- In reusable projects, locate the `calibre-config.json` file in the workspace root
- Read `calibreRoot`, `cliPathRel`, and `libraryPathRel` from this config
- **Validation**: If `calibre-config.json` is missing or contains invalid paths, first try deterministic recovery from the portable workspace layout or `calibre-config.json.bk`; invoke `calibre-setup` only if those recovery paths still fail
- Treat the CLI and default library paths as relative to `calibreRoot` according to the config variables
- If this skill was reached through the `calibre` router, inherit the router's already-validated environment and do not trigger a second setup dialog in the same task

## Available tools

- `Calibre\calibredb.exe`

## Default library

- `Calibre Library`

## Default workflow

1. Target the library explicitly with `--with-library`
2. Resolve the candidate record set with a structured read
3. Reduce the candidate set to exact record ids before any mutation
4. Capture a write-before snapshot for the fields that may change
5. If the snapshot already matches the intended state, short-circuit and report as a no-op
6. Apply the intended mutation with explicit field semantics
7. Perform a fresh structured read to verify the final state
8. If the task is a reversible test or verification fails, restore from the write-before snapshot

## Standard transaction template

- Execute every non-trivial library write as a transaction with six fixed phases: `environment gate`, `resolve ids`, `snapshot`, `normalize intent`, `mutate`, `verify`
- The environment gate reads `calibre-config.json`, resolves `calibredb.exe`, resolves the target library path, and stops immediately if any prerequisite is invalid
- `resolve ids` converts title, author, tag, or identifier searches into exact record ids before a mutating command is constructed
- `snapshot` captures `id`, `title`, and every field that may be changed; if rollback may be needed, the snapshot must be sufficient to restore the prior state without inference
- `normalize intent` converts natural-language requests into typed field operations such as `replace comments`, `clear comments`, or `append tags`
- `mutate` is executed only after the prior phases succeed and only against exact ids
- `verify` is always a fresh machine-readable read of the same ids and fields after the mutation

## Transport and encoding discipline

- Treat PowerShell transport, terminal rendering, and Calibre storage as different layers; do not infer storage correctness from console appearance
- Use inline commands only for simple read-only probes; if the task mixes search, mutation, and verification, write a temporary script into `.trae/scripts/temp/`
- Temporary scripts should emit a single structured JSON result that reports snapshot, intent, and final state
- On Windows, prefer UTF-8 console settings for user-facing output, but treat `list --for-machine` plus `ConvertFrom-Json` as the authoritative verification path
- If a write command prints mojibake, perform a fresh machine-readable read before classifying the operation as failed
- Suppress non-essential stderr noise during machine reads so warning text cannot corrupt the JSON stream

## Failure handling

- `configuration` failure: config file missing, malformed, or points to invalid paths; first try deterministic non-UI recovery, then invoke `calibre-setup` only when this skill is the outermost entry point and recovery still fails
- `resolution` failure: no records match or multiple non-equivalent records remain; report candidates and do not mutate
- `transport` failure: quoting, escaping, or shell parsing breaks the command; move the workflow into a temporary script instead of weakening the operation
- `mutation` failure: `calibredb` rejects the write; stop and report the error without assuming any final state
- `verification` failure: read-back does not equal intended state; enter rollback mode when the task is reversible
- `lock` failure: the library is locked by another Calibre process; retry through Content Server HTTP mode instead of attempting unrelated workarounds

## First-principles model

- The library is an indexed database of records, not a folder of loosely named files
- Titles, authors, and tags are search keys; record ids are mutation targets
- Read operations answer what exists and what state it is in
- Write operations are state transitions and must be anchored to exact record ids
- Verification is a separate read after the write, not trust in command echo
- A safe write requires four distinct states: target resolution, write-before snapshot, intended next state, and verified final state

## Field operation semantics

- Treat every field mutation as one of four operations: `replace`, `append`, `remove`, or `clear`
- Use `replace` when the user provides the exact final value for a scalar field such as `publisher`, `comments`, or `series`
- Use `clear` when the user explicitly wants a field emptied
- Use `append` and `remove` only for set-like or list-like fields such as `tags`, and preserve unaffected values
- Never treat a natural-language request like “修改标签�?as untyped; decide whether the intended semantics are replace or append before writing
- For tags, normalize the working set before writing so the final state is de-duplicated and easy to verify

## Write-before snapshot

- Before any mutation, read and record the target `id`, `title`, and every field that may change
- The snapshot is the rollback source of truth, not memory or prior chat text
- For reversible tests, always report the snapshot state, the intermediate state, and the restored state separately
- If the mutation touches tags, snapshot the whole tag set rather than only the delta
- If multiple records are being mutated, keep a per-record snapshot instead of one merged summary

## Write-after verification

- After every mutation, perform a fresh structured read of the same record ids and fields
- Compare the intended next state with the actual read-back state field by field
- Do not treat command exit code or terminal echo as sufficient verification
- When field links exist, verify linked fields too, such as `author_sort` after author changes
- On Windows terminals, prefer machine-readable read-back because direct `set_metadata` output may contain mojibake

## Rollback mode

- Enter rollback mode when the user asks for a reversible test, when verification fails, or when the mutation scope was broader than intended
- Rollback should restore from the write-before snapshot, not from an inferred or manually reconstructed value
- Scalar fields roll back with `replace` to the snapshotted value, including explicit empty values
- Tag fields roll back by restoring the full snapshotted set, not by trying to reverse individual append or remove operations heuristically
- After rollback, perform another fresh structured read and report the restored final state

## Agent rules

- Always resolve the target library path from `CALIBRE_ROOT` unless the user explicitly wants another library
- If path discovery has not happened yet or the request mixes file conversion or metadata concerns, route through `calibre` first
- When entered from `calibre`, treat configuration as already recovered unless a fresh re-read proves otherwise
- If the workspace already looks like a portable Calibre root, regenerate `calibre-config.json` directly instead of surfacing setup UI
- If `calibre-config.json.bk` exists and validates cleanly, restore it before attempting UI recovery
- Prefer `list`, `search`, and `show_metadata` before destructive commands
- Prefer `list --search ... --fields ... --for-machine` when you need structured search results or verified state
- Use plain `search` only when you need a quick existence check and no user-facing field summary
- When searching Chinese or other non-ASCII metadata on Windows terminals, prefer machine-readable output to avoid mojibake in table output
- Never mutate a record set located only by fuzzy title text if multiple non-equivalent matches remain
- If multiple matches remain but they are clearly the same logical book in duplicate records, state that scope explicitly before mutating all of them
- Before any write, classify the field operation as `replace`, `append`, `remove`, or `clear`
- Before any write, capture a write-before snapshot of all fields that may change
- After changing authors, title, tags, series, or publisher, verify the changed field and any linked sort field when relevant
- Treat `set_metadata` terminal output as non-authoritative and potentially garbled on Windows; trust structured read-back instead
- For tag changes, treat the stored value as a set-like field and decide whether the user wants replacement or preservation of existing tags
- If verification fails, stop the workflow or enter rollback mode instead of silently continuing
- When adding content, preserve the source file unless the user asks to move or replace it
- If `calibredb.exe` reports a database lock ("Another Calibre program is running"), stop direct file-level write attempts and immediately switch to Content Server fallback mode
- In fallback mode, use `--with-library http://localhost:8080/#library_id` (adjusting port as needed) to bypass the SQLite file lock by routing through the running Calibre instance
- For robust PowerShell JSON parsing with `--for-machine`, suppress stderr and join the output array to avoid warning-text corruption: `$json = (& $db ... --for-machine 2>$null) -join ""; $obj = $json | ConvertFrom-Json`
- In one end-to-end task, do not surface the setup UI twice for the same missing-config condition

## Decision process

- If the user asks to find a book, search first and summarize the matching record ids
- If the user asks to inspect one known record, use `show_metadata` or structured `list --fields ... --for-machine`
- If the user asks to modify metadata, first resolve exact ids, classify the field operation semantics, capture the snapshot, then write and read back
- If the title search returns duplicates, decide whether they are the same logical book or different editions before mutating
- If the user asks for a reversible test, report the intermediate state and the restored final state separately
- If the user asks to empty a field, treat it as `clear` instead of `replace` with a guessed placeholder
- If the user asks to add tags, preserve the existing set and apply `append` semantics unless they explicitly want replacement

## Transaction skeleton

```powershell
$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

$configPath = Join-Path $PWD 'calibre-config.json'
if (-not (Test-Path $configPath)) { throw 'calibre-config.json not found' }
$config = Get-Content $configPath -Raw | ConvertFrom-Json
$calibreRoot = $config.calibreRoot
function Resolve-CalibrePath($root, $value) {
    if ([System.IO.Path]::IsPathRooted($value)) { return $value }
    return Join-Path $root $value
}
$libraryPath = Resolve-CalibrePath $calibreRoot $config.libraryPathRel
$cliDir = Resolve-CalibrePath $calibreRoot $config.cliPathRel
$db = Join-Path $cliDir 'calibredb.exe'

$searchJson = (& $db --with-library $libraryPath list --search 'isbn:9786263582972' --fields id,title,comments --for-machine 2>$null) -join ""
$records = $searchJson | ConvertFrom-Json
if (-not $records) { throw 'target not found' }
$record = $records[0]

$snapshot = @{
    id = $record.id
    title = $record.title
    comments = $record.comments
}

$intendedComment = '高效原力：用愉悦心态激发生产力，做更多重要的事'
if ($snapshot.comments -eq $intendedComment) {
    @{
        status = 'no-op'
        snapshot = $snapshot
        final_state = $snapshot
    } | ConvertTo-Json -Depth 5
    exit 0
}

& $db --with-library $libraryPath set_metadata $record.id --field "comments:$intendedComment" *> $null

$verifyJson = (& $db --with-library $libraryPath list --search "id:$($record.id)" --fields id,title,comments --for-machine 2>$null) -join ""
$verified = ($verifyJson | ConvertFrom-Json)[0]

@{
    status = 'success'
    snapshot = $snapshot
    intended_state = @{
        comments = $intendedComment
    }
    final_state = @{
        id = $verified.id
        title = $verified.title
        comments = $verified.comments
    }
} | ConvertTo-Json -Depth 5
```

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
$libraryPath = Resolve-CalibrePath $calibreRoot $config.libraryPathRel
$cliDir = Resolve-CalibrePath $calibreRoot $config.cliPathRel
$db = Join-Path $cliDir 'calibredb.exe'
$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
```

### Read-only lookup

```powershell
$json = (& $db --with-library $libraryPath list --search 'title:"Dune"' --fields id,title,authors --for-machine 2>$null) -join ""
$obj = $json | ConvertFrom-Json
```

```powershell
$json = (& $db --with-library $libraryPath list --search 'authors:"阿德勒"' --fields id,title,authors --for-machine 2>$null) -join ""
$obj = $json | ConvertFrom-Json
```

```powershell
$json = (& $db --with-library $libraryPath list --search 'title:"情绪的解析"' --fields id,title,authors,author_sort,publisher --for-machine 2>$null) -join ""
$obj = $json | ConvertFrom-Json
```

### Single-field write

```powershell
& $db --with-library $libraryPath set_metadata 2008 --field 'authors:艾克曼 & Paul Ekman'
```

```powershell
& $db --with-library $libraryPath set_metadata 1162 --field 'comments:高效原力：用愉悦心态激发生产力，做更多重要的事'
```

### Multi-field write

```powershell
& $db --with-library $libraryPath set_metadata 1080 --field 'comments:' --field 'tags:测试成功,陈钢,GPT-5.4'
```

### Fresh verification

```powershell
$json = (& $db --with-library $libraryPath list --search 'isbn:9787500170037' --fields id,title,comments,tags --for-machine 2>$null) -join ""
$obj = $json | ConvertFrom-Json
```

```powershell
$json = (& $db --with-library $libraryPath list --search 'id:1080' --fields id,title,comments,tags --for-machine 2>$null) -join ""
$obj = $json | ConvertFrom-Json
```

```powershell
$json = (& $db --with-library $libraryPath list --search 'id:1162' --fields id,title,authors,comments --for-machine 2>$null) -join ""
$obj = $json | ConvertFrom-Json
```

### Library import and export

```powershell
& $db --with-library $libraryPath add 'C:\Books\new-book.epub'
```

```powershell
& $db --with-library $libraryPath export 12 --to-dir 'C:\Exports'
```

## Notes

- `calibredb.exe --help` is available and working in this workspace
- A direct test against the default library returned a lock warning because another Calibre process appears to be running
- Library mutation tasks should actively fallback to Content Server HTTP mode if they encounter this lock
- Real-world tests in this workspace showed that structured read-back is more reliable than direct write-command output for Chinese metadata on Windows
- The recommended PowerShell parsing technique uses `-join ""` and `2>$null` to handle stdout noise safely
- Real-world tests in this workspace also showed that tag changes need explicit replace or append semantics, and reversible tests need a write-before snapshot

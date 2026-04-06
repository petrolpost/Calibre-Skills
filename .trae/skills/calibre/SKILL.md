---
name: "calibre"
description: "Routes Calibre ebook tasks to the right sub-skill. Invoke when user asks for any Calibre CLI work involving conversion, metadata, or library operations."
---

# Calibre Router

Use this as the single entry skill for Calibre-related work. Think in terms of objects, operations, and invariants instead of individual commands.

## Entry policy

- Treat this router as the default entry point for most Calibre requests
- Do not hard-require the router when the user request is already narrow, explicit, and clearly matches one specialized skill
- Prefer specialized skills directly only when the task scope is obvious and the required path context is already known
- Use the router whenever task scope is mixed, ambiguous, or path discovery has not been done yet

## First-principles model

- The stable objects are `CALIBRE_ROOT`, ebook files, the Calibre library, and library records
- Every request is one of four operations: resolve environment, resolve target, inspect state, or mutate state
- Routing should be based on the target object and the operation, not on whichever CLI name happens to be mentioned
- A valid task is complete only when the final state has been verified with a fresh read

## When to invoke

- User mentions Calibre, `ebook-convert`, `ebook-meta`, `fetch-ebook-metadata`, or `calibredb`
- User asks for ebook conversion, ebook metadata edits, metadata fetching, or Calibre library operations
- User does not know which Calibre sub-skill should be used
- User wants a single reusable Calibre integration pattern across projects

## Routing rules

- Route to `calibre-convert` when the target object is one or more standalone ebook files and the operation is format transformation or output cleanup
- Route to `calibre-metadata` when the target object is a standalone ebook file and the operation is metadata inspection, metadata mutation, OPF exchange, cover work, or remote metadata lookup
- Route to `calibre-library` when the target object is the managed Calibre library or one or more library records
- Route to `calibre-library` when the user wants to find books by author, title, tag, series, identifier, or keyword inside the Calibre library
- If the request mixes concerns, resolve the path once here and then call the needed specialized skill in sequence

## Path strategy & Configuration

- In any reusable project, all Calibre paths must be resolved dynamically from a `calibre-config.json` file located in the workspace root
- Expected config format: `{"calibreRoot": "...", "cliPathRel": "...", "libraryPathRel": "..."}`
- Keep sub-skill command definitions relative to `calibreRoot` instead of hardcoding machine-specific absolute paths
- Recommended relative layout:
  - `cliPathRel` (e.g., `Calibre`) containing `ebook-convert.exe`, `calibredb.exe`, etc.
  - `libraryPathRel` (e.g., `Calibre Library`) containing the managed database
- **Validation Rule**: Before executing any Calibre command, verify that `calibre-config.json` exists. Read it, and verify the directories actually exist on disk. If the config is missing or paths are invalid, immediately invoke the `calibre-setup` skill to pop up a UI folder selection dialog. After the user completes the setup, re-verify and continue the workflow.

## Default workflow

1. Locate and read `calibre-config.json` in the workspace root. If it is missing or paths are invalid, invoke the `calibre-setup` skill to prompt the user with a UI dialog.
2. Determine `calibreRoot` from the config
3. Identify the target object: file, library, or library record
3. Identify the operation: inspect or mutate
4. If the operation is mutate, require a write protocol before dispatch
5. Dispatch to the specialized sub-skill with paths resolved from `CALIBRE_ROOT`
6. For read tasks, return structured results that are easy to summarize
7. For write tasks, report the result in a fixed structure with snapshot, intent, verification, and rollback status

## Unified write protocol
- Every write task must explicitly identify the target object, the target fields, and the intended state transition before execution
- Every write task must capture a write-before snapshot for the fields that may change
- If the write-before snapshot exactly matches the intended state, the workflow must short-circuit, skip the write operation, and report as a no-op
- Every write task must classify field semantics such as `replace`, `append`, `remove`, or `clear` before calling a specialized skill
- Every write task must perform a fresh read after mutation and compare the verified state with the intended state
- If verification fails or the task is marked reversible, the workflow must enter rollback mode using the captured snapshot
- No write task is complete until the final verified state, or the restored rollback state, has been reported

## Standard result structure

- For read tasks, return: target object, resolved scope, requested fields, and verified current state
- For write tasks, return the result in five sections:
  - target object
  - write-before snapshot
  - operation semantics and intended next state
  - verified final state
  - rollback result if rollback mode was entered
- When the target is ambiguous, report the unresolved candidate set instead of mutating
- When a field is present but looks low quality, distinguish between current stored value and trust judgment

## Agent rules

- Prefer one root-path decision per task instead of repeating absolute paths in every command
- Prefer this router for first contact, then hand off to a specialized skill
- If the current workspace is itself a portable Calibre directory, use the workspace root as `CALIBRE_ROOT`
- If the task is executed from another project, search for the user-provided Calibre root first and then reuse it
- Preserve the distinction between file-level operations and database-backed library operations
- Prefer stable identifiers over fuzzy names before any destructive or mutating action
- Before any write, require the specialized skill to expose the write-before snapshot and the intended field semantics
- For library searches intended for user-facing summaries, prefer machine-readable output over terminal tables
- Treat terminal output from write commands as advisory; trust verified read-back state instead
- Do not accept a write as complete unless the result can be summarized with the standard result structure
- **Temporary Script Management**: Due to PowerShell escaping limitations, executing complex CLI logic inline often fails. You must write the operations into a temporary script (e.g. `test.ps1`) and execute it via `powershell -File`.
- **Environment Isolation**: NEVER write temporary scripts (`.ps1`) into the workspace root. All temporary execution scripts MUST be placed in `.trae/scripts/temp/` and MUST be explicitly deleted via the `DeleteFile` tool immediately after execution and verification to avoid workspace pollution.
- **Static UI Tools**: Reusable UI scripts (like folder dialogs) are permanently stored in `.trae/scripts/UI/`. Do not overwrite or delete them.
- If rollback mode is entered, report both the intermediate mutated state and the restored final state
- If `calibredb` reports a database lock (e.g., "Another Calibre program is running"), keep the task in the library branch and automatically switch to server-aware handling (e.g., `--with-library http://localhost:8080/#library_id`) instead of falling back to file tools

## Example

```powershell
$configPath = Join-Path $PWD 'calibre-config.json'
if (-not (Test-Path $configPath)) { 
    Write-Host "Config missing, invoking calibre-setup skill..."
    # Agent pauses here and runs calibre-setup
}
$config = Get-Content $configPath | ConvertFrom-Json
$calibreRoot = $config.calibreRoot
$libraryPath = Join-Path $calibreRoot $config.libraryPathRel
$db = Join-Path (Join-Path $calibreRoot $config.cliPathRel) 'calibredb.exe'

$json = (& $db --with-library $libraryPath list --search 'title:"超越自由与尊严"' --fields id,title,authors,publisher --for-machine 2>$null) -join ""
$obj = $json | ConvertFrom-Json
```

```text
Target object: library record id 1080
Write-before snapshot: comments="", tags=["汇书网","测试"]
Operation semantics: clear comments, replace tags with ["测试成功","陈钢","GPT-5.4"]
Verified final state: comments="", tags=["测试成功","陈钢","GPT-5.4"]
Rollback result: not entered
```

## Notes

- This router skill is the coordination layer for object resolution, operation selection, and verification
- Specialized skills remain independently callable for focused tasks
- Detailed execution guidance lives in `calibre-convert`, `calibre-metadata`, and `calibre-library`
- The router now defines the write protocol and output contract that specialized skills should satisfy

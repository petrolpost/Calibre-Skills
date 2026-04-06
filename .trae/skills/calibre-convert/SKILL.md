---
name: "calibre-convert"
description: "Converts and polishes ebooks with Calibre CLI. Invoke when user asks to change ebook formats, build EPUB/MOBI/AZW3/PDF, or improve converted output quality."
---

# Calibre Convert

Use this skill for file-to-file ebook conversion workflows. Think in terms of source format, target format, fidelity goals, and verified output state.

## When to invoke

- Prefer invoking `calibre` first for general Calibre requests
- User wants to convert between ebook formats such as EPUB, MOBI, AZW3, PDF, DOCX, TXT, HTML, CBZ, or Markdown
- User wants cleaner output after conversion
- User wants to inspect format-specific conversion flags
- User wants a reproducible CLI-based conversion pipeline instead of the GUI
- Invoke this skill directly when the task is clearly conversion-focused and `CALIBRE_ROOT` is already known

## Path convention

- Locate the `calibre-config.json` file in the workspace root
- Read `calibreRoot` and `cliPathRel` from this config
- **Validation**: If `calibre-config.json` is missing or contains invalid paths, invoke the `calibre-setup` skill to show a UI folder picker
- Treat the CLI tools as relative to `calibreRoot` according to the config variables

## Available tools

- `Calibre\ebook-convert.exe`
- `Calibre\ebook-polish.exe`
- `Calibre\markdown-calibre.exe`
- `Calibre\ebook-meta.exe`

## Default workflow

1. Identify the source file, target format, and required output qualities
2. Choose the simplest conversion path that can satisfy the target format
3. Convert once with focused options instead of stacking speculative flags
4. If the output container supports polishing, polish the produced file only when packaging quality is the issue
5. Inspect the produced file and verify that the requested output exists in the intended format
6. Preserve the original source file unless the user explicitly asks to replace it

## First-principles model

- The source file is the input state
- The output file is a new state in a different container or representation
- Conversion quality depends on input structure, target constraints, and chosen options
- Polishing is a refinement of an output file, not a replacement for wrong conversion logic
- A conversion task is complete only when the output file exists and its basic metadata or format can be read back

## Agent rules

- Always quote Windows paths that contain spaces
- Resolve `CALIBRE_ROOT` once per task and reuse it across all subcommands
- If path discovery has not happened yet or the request mixes metadata or library concerns, route through `calibre` first
- Prefer writing converted files next to the source file or into a clearly named output folder
- If the user only names a target format, infer the output filename from the source basename
- Before using advanced flags, inspect the format-specific help with `ebook-convert.exe input.ext output.ext -h`
- Prefer the minimal option set that addresses the actual defect or requirement
- For Markdown sources, consider `markdown-calibre.exe` when the request is specifically about Markdown-to-ebook generation
- For EPUB or AZW3 cleanup, prefer `ebook-polish.exe` after conversion instead of repeating the conversion unless the content itself is wrong
- Verify the output with a fresh metadata or existence check instead of trusting only the converter exit code
- If output quality is poor, diagnose whether the problem is source structure, conversion options, or post-processing need before retrying

## Decision process

- If the user asks only for a new format, perform a direct conversion and verify the output file
- If the user asks for better rendering or packaging, determine whether the issue belongs to conversion or polishing
- If the source is Markdown, decide whether document generation is the real task rather than generic format conversion
- If the first output is structurally valid but visually poor, iterate with targeted options instead of rewriting the whole command blindly
- If the request implies metadata changes as part of conversion, separate the conversion step from the metadata step and verify each independently

## Common commands

```powershell
$calibreRoot = 'e:\Calibre\Calibre\Calibre Portable'
& $conv 'C:\Books\input.epub' 'C:\Books\output.azw3'
```

```powershell
$calibreRoot = 'e:\Calibre\Calibre\Calibre Portable'
& $conv 'C:\Books\input.docx' 'C:\Books\output.epub' -h
```

```powershell
$calibreRoot = 'e:\Calibre\Calibre\Calibre Portable'
& $polish 'C:\Books\output.epub' 'C:\Books\output-polished.epub'
```

```powershell
$calibreRoot = 'e:\Calibre\Calibre\Calibre Portable'
& (Join-Path $calibreRoot 'Calibre\markdown-calibre.exe') 'C:\Books\manuscript.md' 'C:\Books\manuscript.epub'
```

```powershell
$calibreRoot = 'e:\Calibre\Calibre\Calibre Portable'
& (Join-Path $calibreRoot 'Calibre\ebook-meta.exe') 'C:\Books\output.epub'
```

## Notes

- `ebook-convert.exe --help` is available and working in this workspace
- Conversion options vary by input and output format, so inspect format-specific help before using niche flags
- If output quality is poor, iterate with targeted options instead of stacking many unrelated flags at once
- The stable pattern is identify the real transformation, convert narrowly, then verify the produced artifact

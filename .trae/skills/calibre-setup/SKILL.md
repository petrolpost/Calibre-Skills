---
name: "calibre-setup"
description: "Provides a UI dialog for users to select Calibre CLI and Library paths. Invoke when calibre-config.json is missing, paths are invalid, or user asks to reconfigure."
---

# Calibre Setup

Use this skill to interactively configure the paths required by the Calibre Agent skills. It uses native Windows folder selection dialogs to resolve the program files and library location, supports libraries stored separately from the Calibre binaries, and saves the result to `calibre-config.json`.

## When to invoke

- The `calibre` router skill detects that `calibre-config.json` is missing and deterministic non-UI recovery has already failed.
- The `calibre` router skill detects that the directories specified in `calibre-config.json` do not exist and deterministic non-UI recovery has already failed.
- The user explicitly asks to "reconfigure", "change Calibre path", or "setup Calibre".

## How it works

1. This skill executes a PowerShell script that opens one or more `.NET Windows Forms FolderBrowserDialog` windows.
2. The user selects either the Calibre program directory itself or the Portable root directory that contains the `Calibre` subfolder.
3. The script auto-detects a sibling `Calibre Library` folder when available, and otherwise prompts separately for the library folder so split storage layouts are supported.
4. The script detects the system UI language and switches prompts between Chinese and English automatically.
5. It then generates or overwrites `calibre-config.json` in the workspace root, using relative paths when possible and absolute paths when the program files and library are stored separately.

## Setup Script

The UI dialog logic has been solidified as a reusable tool located at `.trae/scripts/UI/calibre-setup.ps1`.

When invoked, execute the static script directly in the current PowerShell session:

```powershell
& '.\.trae\scripts\UI\calibre-setup.ps1'
```

## Agent rules

- Do not attempt to guess absolute paths if the configuration is broken; always use this UI prompt to let the human decide.
- This skill is the last-resort recovery path, not the first one; portable-layout auto-detection and `calibre-config.json.bk` restoration should be attempted before opening UI.
- The UI prompt is blocking; you must wait for the user to select the folder and close the dialog before proceeding.
- Once `calibre-config.json` is updated successfully, you should seamlessly continue the user's original task by re-invoking the `calibre` router or the relevant sub-skill.
- Treat setup recovery as task-scoped: for one missing-config incident, the workflow should surface this UI once, then continue from a fresh config re-read instead of reopening it downstream.
- Sandbox Execution Constraint: Calibre Portable/CLI MUST be located within the project directory (Trae sandbox workspace). If the user attempts to select a directory outside the project during setup, the script will reject it and prompt them to move the folder inside to prevent security risks.
- In Trae, do not wrap this script in a nested `powershell -File` launch, because that can trigger a sandbox confirmation before the real setup UI appears.
- If the user cancels the dialog, report that the task cannot proceed without valid configuration and wait for further instructions.
- When reading the generated config later, treat `cliPathRel` and `libraryPathRel` as relative-or-absolute values instead of assuming they are always relative.

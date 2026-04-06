---
name: "calibre-setup"
description: "Provides a UI dialog for users to select Calibre CLI and Library paths. Invoke when calibre-config.json is missing, paths are invalid, or user asks to reconfigure."
---

# Calibre Setup

Use this skill to interactively configure the paths required by the Calibre Agent skills. It uses a native Windows folder selection dialog to ensure paths are correct and saves the result to `calibre-config.json`.

## When to invoke

- The `calibre` router skill detects that `calibre-config.json` is missing.
- The `calibre` router skill detects that the directories specified in `calibre-config.json` do not exist.
- The user explicitly asks to "reconfigure", "change Calibre path", or "setup Calibre".

## How it works

1. This skill executes a PowerShell script that opens a `.NET Windows Forms FolderBrowserDialog`.
2. The user selects the base directory for Calibre Portable (or the directory containing `Calibre` and `Calibre Library`).
3. The script validates that the selected directory contains the required subdirectories (or CLI executable).
4. It then generates or overwrites `calibre-config.json` in the workspace root with the valid absolute path.

## Setup Script

The UI dialog logic has been solidified as a reusable tool located at `.trae/scripts/UI/calibre-setup.ps1`.

When invoked, execute the static script directly:

```powershell
powershell -File .trae\scripts\UI\calibre-setup.ps1
```

## Agent rules

- Do not attempt to guess absolute paths if the configuration is broken; always use this UI prompt to let the human decide.
- The UI prompt is blocking; you must wait for the user to select the folder and close the dialog before proceeding.
- Once `calibre-config.json` is updated successfully, you should seamlessly continue the user's original task by re-invoking the `calibre` router or the relevant sub-skill.
- If the user cancels the dialog, report that the task cannot proceed without valid configuration and wait for further instructions.
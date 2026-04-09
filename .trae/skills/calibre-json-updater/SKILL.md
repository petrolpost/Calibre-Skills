---
name: "calibre-json-updater"
description: "将 JSON 格式的图书 Meta 信息更新到 Calibre 库中对应 ISBN 的图书。Invoke when user wants to apply JSON metadata to a specific ISBN in the library."
---

# Calibre JSON Meta Updater

This skill takes a Calibre-compatible JSON metadata object and an ISBN, finds the corresponding book in the Calibre library, and applies the metadata fields to the record. It strictly follows the `calibre-library` transaction template to ensure safety and atomicity.

## When to invoke
- User has previously fetched or prepared JSON metadata and wants to update the library book matching the ISBN.
- User wants to batch update multiple fields for an ISBN in the library from a JSON object.

## Available tools
- `calibredb.exe`

## Workflow
1. Parse the provided JSON metadata.
2. Execute the registered reusable script `Update-Meta.ps1` located in this skill's directory (`.trae/skills/calibre-json-updater/Update-Meta.ps1`) by passing the JSON data to the `-JsonData` parameter.
3. The script will automatically execute the 7-phase `calibre-library` transaction:
   - `environment gate`: Load config, resolve paths.
   - `conflict gate`: Check for running processes, do not force kill. When CLI explicitly reports that a Web/Content Server path should be used, probe HTTP connectivity first; only switch to HTTP mode when the probe succeeds, otherwise retry CLI once.
   - `resolve ids`: Use `calibredb search isbn:<ISBN>` to find exact record IDs.
   - `snapshot`: Capture current metadata before modifying.
   - `normalize intent`: Map JSON fields to `calibredb set_metadata` operations.
   - `mutate`: Execute `calibredb set_metadata` with the constructed field arguments.
   - `verify`: Read back with `calibredb list --for-machine` (including external drive prewarm rules) to confirm changes.
4. Treat the script output as authoritative only when `status` is `success` or `no-op`; inspect `failed_fields` when verification fails.

## JSON Format Expectation
```json
{
  "isbn": "9786263582972",
  "title": "Example Title",
  "authors": ["Author 1", "Author 2"],
  "publisher": "Example Publisher",
  "pubdate": "2023-01-01",
  "comments": "Book description...",
  "tags": ["Tag1", "Tag2"]
}
```

## Script Usage

Instead of generating raw code, you MUST invoke the registered reusable script for this skill:

```powershell
$jsonInput = @"
{
  "isbn": "9786263582972",
  "title": "New Title",
  "authors": ["Author A", "Author B"],
  "publisher": "New Publisher",
  "comments": "Updated comments.",
  "tags": ["Tag A", "Tag B"]
}
"@

.\.trae\skills\calibre-json-updater\Update-Meta.ps1 -JsonData $jsonInput
```

For efficiency in Agent workflows, prefer:
```powershell
.\.trae\skills\calibre-json-updater\Update-Meta.ps1 -JsonData $jsonInput -ReadProfile intent-only -OutputProfile lite
```

See the registered usage guide [Update-Meta.md](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/calibre-json-updater/Update-Meta.md) for the parameter contract and result schema.

## Failure Handling
- If the ISBN is not found in the library, report the missing record gracefully.
- If CLI failure text indicates Web/Content Server fallback, the script must test HTTP connectivity before switching modes; if HTTP is unavailable, retry CLI once and only then report the direct-path failure.
- If a pre-check conflict exists, do not assume HTTP fallback is usable until the probe succeeds.
- If verification fails, trust the script's `failed_fields` and `status = verification_failed`; do not describe the mutation as completed.
- If the script returns `status = error`, surface the `message` field directly and stop the workflow.

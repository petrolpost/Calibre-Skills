---
name: "calibre-isbn-fetcher"
description: "根据 ISBN 在权威网站抓取图书 Meta 信息，并转化为 Calibre 兼容的 JSON 格式。Invoke when user asks to fetch metadata for an ISBN from the web."
---

# Calibre ISBN Meta Fetcher

This skill searches and fetches book metadata from authoritative websites (via Calibre's metadata plugins like Amazon, Douban, Google Books) using an ISBN, and formats the output into a Calibre-compatible JSON structure.

## When to invoke
- User wants to get, search, or fetch metadata for a specific ISBN from the internet.
- User wants to prepare a JSON metadata payload for later updating into the Calibre library.

## Available tools
- `fetch-ebook-metadata.exe`

## Workflow
1. Execute the registered reusable script `Fetch-Meta.ps1` located in this skill's directory (`.trae/skills/calibre-isbn-fetcher/Fetch-Meta.ps1`) with the target ISBN.
2. **Check Result**: 
   - The script will automatically handle config parsing, environment isolation, and network fetching.
    - It outputs a single structured JSON result with `status`, `fetch_status`, `diagnostics`, `requires_confirmation`, and `data`.
3. **AI Content Enrichment (or Generation)**: 
   - DO NOT blindly pass the JSON forward.
    - You MUST pause, read `data.raw_comments` and `data.raw_tags` (or lack thereof).
    - If structured bibliographic fields such as `title`, `authors`, `publisher`, or `pubdate` are missing, prefer keeping them empty or marking them as待确认; do not silently fabricate authoritative metadata.
    - You may use your own internal knowledge or other corroborating sources to enrich `comments` and `tags`, but the final output should make any uncertain structured fields explicit.
   - Rewrite/generate the summary and tags strictly following the `AI Enrichment Prompts` below.
4. Construct a standard Calibre-compatible JSON object containing all required fields.
5. Print the JSON object so the user can inspect/verify it before applying.

## AI Enrichment Prompts

When the raw metadata is fetched, the Agent MUST use its LLM capabilities to rewrite the `comments` and `tags` fields based on the raw data (and its own knowledge of the book) using the following formats:

### Comments Format
```markdown
## 该图书的核心思想与价值主张 
- 一句话定义：用精炼的语言概括这本书“主要解决什么问题”或“核心论点是什么”。 
- 深度解读：分点阐述书中的 2-3 个关键概念或理论框架。 
  要求：不要只罗列名词，要解释其背后的逻辑和对读者的实际意义。 
  格式：使用加粗的小标题 + 具体解释。 
## 内容结构拆解（可视化的目录） 
- 如果书籍有明显的逻辑分块（如“三部曲”、“上下篇”或“核心维度”），请用列表或简易表格的形式展示。 
- 重点提炼书中最实用或最独特的章节内容（例如：“全书最精华的八大维度”、“实操性最强的十大提议”）。 
## 推荐理由与阅读建议 
- 为什么值得读：列出 3 个核心理由（如：新手友好、大师经验、颠覆认知等）。 
- 适合人群：明确指出谁最需要读这本书。 
- 阅读方法：给出具体的阅读建议（如：“建议配合另一本书阅读”、“重点看注释”、“当作工具书查阅”）。
```

### Tags Format
Provide a list of tags (as a JSON array of strings) covering:
- Core concepts (核心词)
- Theoretical terms (理论词)
- Related books or competitive titles to build a knowledge network (同类竞品或互补书籍)

## Script Usage

Instead of generating raw code, you MUST invoke the registered reusable script for this skill:

```powershell
.\.trae\skills\calibre-isbn-fetcher\Fetch-Meta.ps1 -ISBN "9786263582972"
```

For quieter output in Agent workflows:
```powershell
.\.trae\skills\calibre-isbn-fetcher\Fetch-Meta.ps1 -ISBN "9786263582972" -DiagnosticsMaxLines 40
```

See the registered usage guide [Fetch-Meta.md](file:///e:/workspaces/新建文件夹/Calibre-Skills/.trae/skills/calibre-isbn-fetcher/Fetch-Meta.md) for the input contract and output schema.

Once the script outputs the initial raw payload, you as the AI Agent MUST intercept `data.raw_comments` and `data.raw_tags`, re-process them through LLM rewriting (AI Enrichment), and then output the final JSON.

## Failure Handling
- If `fetch-ebook-metadata.exe` fails to find the book or the connection times out, **DO NOT throw an error or abort**. Preserve the structured result with `status = fallback`, keep uncertain bibliographic fields empty, and use `diagnostics` plus `requires_confirmation` to communicate uncertainty.
- If the OPF file is not created, rely on the script's `diagnostics` field for troubleshooting and proceed only with clearly marked enrichment behavior.

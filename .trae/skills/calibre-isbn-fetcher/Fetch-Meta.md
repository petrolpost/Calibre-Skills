# Fetch-Meta.ps1

## 📌 功能简介
`Fetch-Meta.ps1` 是一套高度可复用的参数化脚本，专为 `calibre-isbn-fetcher` 技能而设计。它利用 Calibre 的内置抓取工具联网获取指定 ISBN 的图书元数据。

## 🎯 解决痛点
取代了每次遇到不同 ISBN 都要重新生成、硬编码大量执行脚本的做法。AI Agent 或用户可以通过传递简单的参数（`-ISBN`）即可反复执行。

## ⚙️ 核心机制
- 自动解析 `calibre-config.json` 获取运行环境。
- 调用 `fetch-ebook-metadata.exe` 导出临时 `.opf` (XML) 文件。
- 安全提取标题、作者、出版社及原始 `comments` (简介) 和 `tags` (标签)。
- **降级机制**：即使遇到网络超时未能下载到 OPF，脚本也不会崩溃，而是输出一个空字段的 JSON 对象。后续 AI 可直接接管进行生成填补。

## 🚀 使用方法

**基本调用**
```powershell
.\.trae\skills\calibre-isbn-fetcher\Fetch-Meta.ps1 -ISBN "9787516827208"
```

## 📋 预期输出格式
执行后，脚本将标准输出一段结构化 JSON：

```json
{
  "status": "success",
  "fetch_status": "fetched",
  "requires_confirmation": [],
  "diagnostics": [],
  "data": {
    "isbn": "9787516827208",
    "title": "书籍标题",
    "authors": ["作者名"],
    "publisher": "出版社名",
    "pubdate": "2023-01-01",
    "raw_comments": "这是抓取到的原始长篇大论简介...",
    "raw_tags": ["原标签1", "原标签2"]
  }
}
```

> **注意 1：** 该输出并非最终形态。收到此 JSON 后，Agent 应暂停脚本执行，将 `data.raw_comments` 与 `data.raw_tags` 提取出，按照 Prompt 模板要求使用 LLM 能力进行深度总结重写。
>
> **注意 2：** 当 `status = "fallback"` 时，`data.title`、`data.authors`、`data.publisher`、`data.pubdate` 等结构化字段可能为空；这些字段应视为待确认信息，不应被静默当作权威元数据写回数据库。

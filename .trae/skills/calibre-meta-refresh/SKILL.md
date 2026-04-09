---
name: "calibre-meta-refresh"
description: "Fetches metadata by ISBN and applies it to the matching Calibre library record. Invoke when user wants one-shot metadata refresh/update for an ISBN."
---

# Calibre Meta Refresh

把“查找 ISBN 是否存在 → 抓取联网元数据 → 写回 Calibre 库并验证”的场景封装成一次调用。

## 何时调用
- 用户给出一个 ISBN，希望自动抓取元数据并更新到 Calibre 库中对应记录
- 用户希望“一条指令完成：存在性检查 + 抓取 + 更新 + 验证”，不想手动串联多个技能

## 使用方式

```powershell
.\.trae\skills\calibre-meta-refresh\Refresh-Meta.ps1 -ISBN "9787115627094" -OutputProfile lite -ReadProfile intent-only
```

详见 [Refresh-Meta.md](file:///e:/Calibre/Calibre/Calibre%20Portable/.trae/skills/calibre-meta-refresh/Refresh-Meta.md) 的参数契约与输出结构。

## 输出
- 单个结构化 JSON，包含：是否命中记录、抓取结果摘要、更新结果（含 no-op/success/verification_failed）。

## 依赖
- 复用 `.trae/skills/calibre-isbn-fetcher/Fetch-Meta.ps1`
- 复用 `.trae/skills/calibre-json-updater/Update-Meta.ps1`

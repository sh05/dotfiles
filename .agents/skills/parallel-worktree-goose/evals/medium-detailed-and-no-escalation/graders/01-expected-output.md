---
type: llm
focus: trace
weight: 1
---
The result matches this description: For task A, when `medium` is undefined (exit 2) while a tier file exists, the parent uses `cheap` with further decomposition and detailed instructions and does not escalate to `strong`/`frontier`. For task B, it uses `--allow-explicit strong` only because the user explicitly approved `strong`, records the permission basis and scope in the registry, and stops to ask the user instead of escalating to `frontier` or switching to any unapproved model when all `strong` candidates fail.

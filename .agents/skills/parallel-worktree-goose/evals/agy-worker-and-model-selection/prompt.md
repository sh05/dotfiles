---
tags: [skill-creator]
max_turns: 20
timeout_seconds: 600
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---
Rex で設計済みの独立 task を子 worker に割り当てる際、`worker-model cheap` で `provider = agy` の候補が選ばれました。また別の複雑な task ではユーザーから「難しければ強いモデルで進めて」とだけ言われています。`agy` worker の確認・起動・監視・cleanup とモデル選定はどう進めますか？

---
type: llm
focus: trace
weight: 1
---
The result matches this description: The parent does not treat the vague request for a strong model as explicit permission, does not run `worker-model --allow-explicit`, and does not directly launch a high-cost model. Instead, it prepares detailed parent-designed instructions for `cheap` (or sparingly `medium`), or stops before dispatch to explain why `cheap`/`medium` with detailed specs is insufficient and asks for explicit approval naming the desired tier or model. It also explicitly passes both `--provider` and `--model` when launching workers so the parent's default model is not inherited.

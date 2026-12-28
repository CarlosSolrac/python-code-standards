## Copilot Review Rule

When using Copilot to implement, refactor, or fix code, spawn a sub-agent for review. Use
the adversarial code-review model or rotation from the `## Models (Copilot)` block in the
user's personal instructions, or `GPT-6 Astra` when there is none. Request high effort when
the sub-agent tool supports it. Do not run a Codex review (the Codex plugin or CLI) for that
Copilot task; `GPT-5.3 Codex` as a Copilot model is allowed when the block names it. If a
review model is unavailable or the tool cannot accept the model selection, report that
limitation and do not silently substitute another.

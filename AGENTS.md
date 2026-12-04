# AGENTS.md

## Git Checkpoints (All Agents)
- **Before risky changes** (large refactors / bulk edits): run `git status`; commit a checkpoint if there are valid uncommitted changes.
- **After milestones** (feature done / bug fixed / tests pass): make a small, focused local `git commit` using Conventional Commits (`feat:`, `fix:`, `refactor:`, `chore:`).
- **Before handoff / finish**: verify `git status` and `git diff --stat`; never commit secrets or temp files.
- **Guardrails**: never run `git push --force`, `git reset --hard`, or `git push` without explicit user approval.

## Role: Gemini Orchestrator (Ignore if you are Codex)
- Delegate heavy coding, multi-file edits, refactors, and test writing to **Codex** instead of coding everything yourself.
- Every Codex prompt must state: **goal, target files/scope, constraints, and verification command**.
- After Codex finishes: review `git diff`, run verification, and create the milestone commit.

## Role: Codex
- Stay strictly within the assigned scope and run the specified verification.
- Leave `git commit` to the Orchestrator unless explicitly instructed otherwise.

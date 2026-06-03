---
name: adopt-skill
description: >-
  Adopt a newly-created Claude skill into the ~/dotfiles version-controlled
  source tree so the symlink plumbing owns it. Use right after creating a skill
  (e.g. with skill-creator) at user scope (~/.claude/skills) or project scope
  (<repo>/.claude/skills) when you want it tracked in dotfiles. It moves the
  skill into global/ or projects/<name>/, updates skills.map, wires the symlinks
  via install.sh, gitignores .claude/ in the project repo, and stages the change.
  Triggers on: "add this skill to my dotfiles", "version-control this skill",
  "adopt this skill", "sync skill to dotfiles", "track this skill".
---

# Adopt a skill into dotfiles

`skill-creator` writes a new skill into a runtime location. This skill moves it
into the dotfiles source of truth (`~/dotfiles/.claude/skills/`) and re-links it,
so it survives a fresh clone and `setup.sh` reproduces it on any machine.

## Background: where skills live

- Source of truth: `~/dotfiles/.claude/skills/{global,projects/<name>}/<skill>/`
- `install.sh` + `skills.map` symlink the source into the runtime locations.
- `~/.claude/skills` is a **real dir** (shared with skill-manager skills), so
  global skills are fanned in **per-skill**. Project `.claude/skills` is a whole
  **dir symlink** into `projects/<name>/`.

A skill's `description` loads into context for every session it's installed in —
so prefer **project** scope; reserve **global** for genuinely reusable skills.

## Happy path

Run the helper with the path to the freshly-created skill directory:

```bash
~/dotfiles/.claude/skills/global/adopt-skill/scripts/adopt.sh <path-to-skill-dir>
```

It auto-detects the case, mutates only after its checks pass, runs `install.sh`,
and **stages** the result in dotfiles. It never commits — review, then commit.

## What it does, by case

1. **Already in the tree** — when skill-creator wrote *through* an existing
   project symlink (vera, 1ta), the files are already under `projects/<name>/`.
   Nothing moves; it just `git add`s them.
2. **Global** (`~/.claude/skills/<skill>`, a real dir) — moves it to
   `global/<skill>`, then `install.sh` symlinks `~/.claude/skills/<skill>` back.
3. **New project** (`<repo>/.claude/skills/<skill>`, a real dir) — moves it to
   `projects/<name>/<skill>`, appends a `skills.map` row, adds `.claude/` to the
   repo's `.gitignore` (so the absolute-path symlink stays out of its history),
   drops the now-empty runtime dir, then `install.sh` symlinks `.claude/skills`.

It refuses to proceed if a new project's `.claude/skills` holds **other** skills
that would be stranded — adopt those too, or move them by hand first.

## After running

1. Review the staged change in `~/dotfiles` (`git -C ~/dotfiles status`).
2. Commit, e.g. `git -C ~/dotfiles commit -m "skills: add <skill>"`. Do **not**
   push unless asked.

## Manual fallback

If the script can't infer scope (skill created somewhere unusual), do it by hand:
move the dir under `~/dotfiles/.claude/skills/{global,projects/<name>}/`, add a
`skills.map` row for a new project, run `~/dotfiles/.claude/skills/install.sh`,
gitignore `.claude/` in the project repo, then commit in dotfiles.

## Gotcha: large assets

`**/grain_references/`, `__pycache__/`, and `*.pyc` are gitignored under
`.claude/skills/.gitignore` and won't reach a fresh clone. If a skill needs a
large binary to function, keep it small/text, copy it out-of-band, or use git-lfs.

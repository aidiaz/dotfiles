#!/usr/bin/env bash
#
# adopt.sh -- pull a skill that was just created in a runtime location into the
# dotfiles source tree so it's version-controlled and the symlink plumbing owns
# it. Safe to run from anywhere; mutates only after all checks pass.
#
# Usage: adopt.sh <path-to-skill-dir>
#
# Three cases, detected automatically:
#   1. Already in the source tree (skill-creator wrote through a project symlink,
#      e.g. vera/1ta) -> nothing to move, just stage it in dotfiles.
#   2. Global, at ~/.claude/skills/<skill> (a real dir) -> move into global/.
#   3. Project, at <repo>/.claude/skills/<skill> (a real dir) -> move into
#      projects/<name>/, add a skills.map row if the project is new, gitignore
#      .claude/ in the repo, then re-link.
#
# In cases 2 and 3 it runs install.sh to (re)create the symlinks, then stages
# the change in dotfiles. It never commits -- you review and commit yourself.
#
set -euo pipefail

DOTFILES="${DOTFILES_DIR:-$HOME/dotfiles}"
SKILLS_SRC="$DOTFILES/.claude/skills"
MAP="$SKILLS_SRC/skills.map"
INSTALL="$SKILLS_SRC/install.sh"

die()  { printf 'adopt: error: %s\n' "$1" >&2; exit 1; }
note() { printf 'adopt: %s\n' "$1"; }

[ $# -eq 1 ] || die "usage: adopt.sh <path-to-skill-dir>"
raw="$1"
[ -d "$raw" ]            || die "not a directory: $raw"
[ -f "$raw/SKILL.md" ]  || die "no SKILL.md in $raw (not a skill dir?)"

skill="$(basename "$raw")"
logical="$(cd "$raw" && pwd)"     # keeps any symlink in the path
phys="$(cd "$raw" && pwd -P)"     # resolves symlinks to the real location

# --- Case 1: already physically inside the dotfiles source tree -----------------
case "$phys/" in
  "$SKILLS_SRC"/*)
    note "already in source tree ($phys) -- created through a project symlink"
    git -C "$DOTFILES" add "$phys"
    note "staged. review and commit in $DOTFILES"
    exit 0
    ;;
esac

# --- Determine scope from the logical location ---------------------------------
home_skills="$HOME/.claude/skills"
if [ "$(dirname "$logical")" = "$home_skills" ]; then
  scope="global"
  dest="$SKILLS_SRC/global/$skill"
elif [[ "$logical" == */.claude/skills/"$skill" ]]; then
  repo="${logical%/.claude/skills/$skill}"
  name="$(basename "$repo")"
  scope="project"
  dest="$SKILLS_SRC/projects/$name/$skill"
  runtime="$repo/.claude/skills"
else
  die "can't infer scope from $logical -- move it into $SKILLS_SRC by hand"
fi

[ -e "$dest" ] && die "destination already exists: $dest"

# Pre-flight for a new project: refuse if sibling skills would be stranded when
# install.sh turns .claude/skills into a symlink.
if [ "$scope" = "project" ] && [ ! -L "$runtime" ]; then
  others="$(ls -A "$runtime" | grep -vFx "$skill" || true)"
  [ -n "$others" ] && die "other entries remain in $runtime ($others) -- adopt them too first"
fi

note "scope: $scope"
note "from:  $logical"
note "to:    $dest"

# --- Move into the source tree -------------------------------------------------
mkdir -p "$(dirname "$dest")"
mv "$logical" "$dest"

if [ "$scope" = "project" ]; then
  # Add a skills.map row for a brand-new project.
  if ! grep -qE "^[[:space:]]*projects/$name([[:space:]]|/)" "$MAP"; then
    printf 'projects/%-8s developer/%s/.claude/skills   dir\n' "$name" "$name" >> "$MAP"
    note "added skills.map row: projects/$name"
  fi
  # Drop the now-empty runtime dir so install.sh can symlink it cleanly.
  if [ -d "$runtime" ] && [ ! -L "$runtime" ] && [ -z "$(ls -A "$runtime")" ]; then
    rmdir "$runtime"
  fi
  # Keep the absolute-path symlink out of the project repo's history.
  if git -C "$repo" rev-parse --git-dir >/dev/null 2>&1 \
     && ! git -C "$repo" check-ignore -q .claude 2>/dev/null; then
    printf '.claude/\n' >> "$repo/.gitignore"
    note "added .claude/ to $repo/.gitignore"
  fi
fi

# --- Wire symlinks + stage -----------------------------------------------------
"$INSTALL"
git -C "$DOTFILES" add "$SKILLS_SRC"
note "done. staged in $DOTFILES -- commit when ready:"
note "  git -C $DOTFILES commit -m 'skills: add $skill'"

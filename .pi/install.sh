#!/usr/bin/env bash
#
# Pi agents + prompts + subagent extension installer.
#
# Symlinks the agents/prompts you author into ~/.pi/agent/ and wires up the
# bundled subagent extension (symlinked from the globally-installed pi package
# so it tracks pi updates -- no fork). Idempotent; safe to re-run.
#
#   Source of truth : ~/dotfiles/.pi/{agents,prompts}
#   Runtime         : ~/.pi/agent/{agents,prompts,extensions/subagent}
#
# Mirrors the pattern in ~/dotfiles/.claude/skills/install.sh.
#
set -euo pipefail

dotfiles_pi="${HOME}/dotfiles/.pi"
pi_agent="${HOME}/.pi/agent"

link_one() {  # link_one <src> <dst>
  local src="$1" dst="$2"
  if [ -L "$dst" ]; then
    if [ "$(readlink -- "$dst")" = "$src" ]; then
      printf 'ok     %s\n' "$dst"
      return
    fi
    rm -- "$dst"
  elif [ -e "$dst" ]; then
    local bak="${dst}.bak.$(date +%Y%m%d%H%M%S)"
    mv -- "$dst" "$bak"
    printf 'backup %s -> %s\n' "$dst" "$bak"
  fi
  mkdir -p -- "$(dirname -- "$dst")"
  ln -s -- "$src" "$dst"
  printf 'link   %s -> %s\n' "$dst" "$src"
}

# 1) Agents and prompts (whole-dir symlinks, owned by this repo).
mkdir -p "$pi_agent"
link_one "${dotfiles_pi}/agents" "${pi_agent}/agents"
link_one "${dotfiles_pi}/prompts" "${pi_agent}/prompts"

# 2) Bundled subagent extension (symlink from the global pi package so it
#    tracks updates). Resolve the package root via npm.
pi_pkg_dir=""
if command -v npm >/dev/null 2>&1; then
  npm_root="$(npm root -g 2>/dev/null || true)"
  if [ -d "${npm_root}/@earendil-works/pi-coding-agent/examples/extensions/subagent" ]; then
    pi_pkg_dir="${npm_root}/@earendil-works/pi-coding-agent"
  fi
fi
if [ -z "$pi_pkg_dir" ]; then
  # Fallback: resolve via node.
  pi_pkg_dir="$(node -e "try{console.log(require.resolve('@earendil-works/pi-coding-agent/package.json').replace(/\/package\.json$/,''))}catch(e){console.log('')}" 2>/dev/null || true)"
fi

if [ -n "$pi_pkg_dir" ] && [ -d "${pi_pkg_dir}/examples/extensions/subagent" ]; then
  ext_src="${pi_pkg_dir}/examples/extensions/subagent"
  ext_dst="${pi_agent}/extensions/subagent"
  mkdir -p "$ext_dst"
  for f in index.ts agents.ts; do
    if [ -f "${ext_src}/${f}" ]; then
      link_one "${ext_src}/${f}" "${ext_dst}/${f}"
    fi
  done
  # The extension's sample agents/ and prompts/ are NOT symlinked: we ship our
  # own team in ~/dotfiles/.pi/{agents,prompts}. Only the extension code runs.
  printf 'ext    subagent extension wired from %s\n' "$pi_pkg_dir"
else
  printf 'warn   pi package not found; skipping subagent extension wiring.\n' >&2
  printf '       Install pi (npm i -g @earendil-works/pi-coding-agent) and re-run.\n' >&2
fi

printf 'Pi agent team install complete.\n'
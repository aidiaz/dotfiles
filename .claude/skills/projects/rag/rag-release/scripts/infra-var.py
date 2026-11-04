#!/usr/bin/env python3
"""Change one variable default in cloud-infra's rag/variables.tf on a fresh
branch off main, and commit. Never pushes: prints the push command.

    infra-var.py poll_paused true
    infra-var.py image_tag 0123456789abcdef0123456789abcdef01234567
    infra-var.py embed_accelerator l4 --dir ~/developer/cloud-infra

Strings are quoted for you; true/false and numbers are written bare.
"""

import argparse
import re
import subprocess
import sys
from pathlib import Path


def sh(*args: str, cwd: Path) -> str:
    return subprocess.run(
        args, cwd=cwd, check=True, capture_output=True, text=True
    ).stdout.strip()


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    ap.add_argument("variable")
    ap.add_argument("value")
    ap.add_argument("--dir", default=str(Path.home() / "developer" / "cloud-infra"))
    a = ap.parse_args()
    repo = Path(a.dir)
    tf = repo / "rag" / "variables.tf"
    if not tf.exists():
        print(f"{tf} not found; clone StrongbyForm/cloud-infra or pass --dir")
        return 2

    dirty = sh("git", "status", "--porcelain", "--untracked-files=no", cwd=repo)
    if dirty:
        print(
            "cloud-infra has uncommitted tracked changes; commit or stash them first:"
        )
        print(dirty)
        return 2

    sh("git", "fetch", "--quiet", "origin", "main", cwd=repo)
    slug = re.sub(r"[^a-z0-9]+", "-", a.value.lower())[:24].strip("-") or "value"
    branch = f"rag/{a.variable}-{slug}"
    sh("git", "checkout", "--quiet", "-B", branch, "origin/main", cwd=repo)

    text = tf.read_text()
    block = re.search(rf'variable "{re.escape(a.variable)}" \{{.*?\n\}}', text, re.S)
    if not block:
        print(f'no variable "{a.variable}" in rag/variables.tf')
        return 2
    bare = a.value in ("true", "false") or re.fullmatch(r"-?\d+(\.\d+)?", a.value)
    literal = a.value if bare else f'"{a.value}"'
    new_block, n = re.subn(
        r"(\n\s*default\s*=\s*)[^\n]*", rf"\g<1>{literal}", block.group(0), count=1
    )
    if n != 1:
        print(f'variable "{a.variable}" has no default line')
        return 2
    if new_block == block.group(0):
        print(f"{a.variable} already is {literal} on main; nothing to do")
        return 0
    tf.write_text(text.replace(block.group(0), new_block))

    print(sh("git", "diff", "--", "rag/variables.tf", cwd=repo))
    sh("git", "add", "rag/variables.tf", cwd=repo)
    sh("git", "commit", "--quiet", "-m", f"rag: {a.variable} = {literal}", cwd=repo)
    print(f"\ncommitted on {branch} in {repo}. To open the PR (ask first):")
    print(f"  git -C {repo} push -u origin {branch}")
    print("  gh pr create --repo StrongbyForm/cloud-infra --fill")
    return 0


if __name__ == "__main__":
    sys.exit(main())

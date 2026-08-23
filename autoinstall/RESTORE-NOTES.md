# Restoring fabtech-02 from the encrypted Drive backup

Companion to `user-data`. That file rebuilds the **base system**; this one
rebuilds **you** — identity, history, work trees, agent setup.

Written 2026-08-23 while restoring the `2026-08-21` backup onto Ubuntu 26.04
(resolute). Everything below was executed and verified. Where the backup's own
`README.md` / `TRIAGE.md` / `RESTORE.md` disagree with this file, **this file is
right** — those docs were written before the last backup run and were never
updated. The specific errors are listed at the end.

---

## 0. Before anything

You need the GPG passphrase from `.gpg-passphrase`. It lived on the wiped disk.
Without it nothing decrypts and there is no escrow.

```bash
sudo apt install -y rclone zstd gnupg git
rclone config          # new remote "gdrive", storage: drive, scope: 2 (READ-ONLY)
```

Scope **2**, not 1. The backup's docs say full access, but a restore only reads.
A read-only token cannot damage the corporate Drive if it leaks.

Put the passphrase in a mode-600 file rather than typing it 15 times:

```bash
touch ~/.gpg-pass && chmod 600 ~/.gpg-pass && nano ~/.gpg-pass   # one line
```

---

## 1. Fetch and verify

Pull **tier by tier**, verifying each, rather than one 20 GB transfer. A crash
then costs one tier instead of everything.

```bash
R=gdrive:backups/fabtech-02-2026-08-21
rclone copy "$R" ~/restore --include 'UPLOADED.SHA256' --include '*.md' --checksum
rclone copy "$R" ~/restore --include 't0-critical.tar.zst.gpg' --checksum --drive-chunk-size 128M
cd ~/restore && sha256sum -c UPLOADED.SHA256 2>/dev/null | grep -v ': OK$'
```

**Always pass `--checksum`.** rclone's default size+modtime comparison does not
catch a truncated transfer. During this restore the machine lost power mid-copy
and left `developer-full.tar.zst.gpg` at *exactly the right byte count* with a
corrupt tail — ext4 replayed the metadata but not the data. Only sha256 caught
it. Delete and re-fetch any file that fails; do not try to repair it.

A completed rclone transfer has the **source mtime** (2026-08-21). A file with
today's date is unfinished, even if the size looks right.

Decrypt what you need, when you need it:

```bash
gpg --batch --quiet --yes --pinentry-mode loopback --passphrase-file ~/.gpg-pass \
    --decrypt --output FILE.tar.zst FILE.tar.zst.gpg
```

Expect **117 archives**, ~19.5 GiB. The docs say "129 archives" — that counts
pre-consolidation, before `40-upload.sh` packs all of `critical/` into one
tarball. 117 is correct; the manifest is self-consistent.

---

## 2. Identity — first, because nothing else works without it

```bash
tar -xf t0-critical.tar     # after zstd -d
cd ~/restore/critical/identity
```

**Use `cp -a src/. dst/`, never `cp -a src dst`.** `~/.ssh` and `~/.gnupg`
already exist on a fresh install, and `cp -a src dst` copies *into* an existing
directory — you get `~/.ssh/ssh/id_ed25519`, the later `chmod 600 ~/.ssh/id_*`
matches nothing, and `ssh -T` fails with no obvious cause. The backup itself
contains a fossil of this exact mistake (`ssh/.ssh/` holding a byte-identical
duplicate of all 21 files, plus a stray directory named `cp`) — skip those when
copying.

```bash
cp -a critical/identity/ssh/. ~/.ssh/     # skip the nested .ssh/ and cp/ fossils
cp -a critical/identity/gnupg/. ~/.gnupg/ # skip the nested .gnupg/ fossil
cp -a critical/identity/gcloud ~/.config/gcloud
cp -a critical/identity/gws    ~/.config/gws
cp    critical/identity/vault_pass2.yml ~/
chmod 700 ~/.ssh ~/.gnupg ~/.gnupg/private-keys-v1.d
chmod 600 ~/.ssh/authorized_keys ~/.ssh/known_hosts* ~/vault_pass2.yml
for k in ~/.ssh/id_ed25519 ~/.ssh/id_ed25519_*; do
  case "$k" in *.pub) chmod 644 "$k";; *) chmod 600 "$k";; esac
done
ssh -T git@github.com     # expect: Hi aidiaz!
```

9 private keys. Six are passphrase-protected (`data_analytics`, `dev_deploy`,
`erp`, `github`, `github_days`, `vera`); three are not.

`~/.ssh/config` is a symlink into `~/dotfiles` and dangles until step 4.

**There is no PGP key in this backup.** `pubring.kbx` is 32 bytes — an empty
keybox, never populated. The single file in `private-keys-v1.d` is an SSH key
held by gpg-agent (see `sshcontrol`). If you expect to sign commits with GPG,
that key does not exist and never did.

---

## 3. History — before the shell config, or you lose it

`~/.zsh_history` is ~6.3k lines. The old `.zshrc-linux` capped `SAVEHIST` at
5000 with `hist_ignore_all_dups`, so opening one zsh session with that config
active rewrites the file truncated and deduplicated. `zsh-autosuggestions` and
fzf `Ctrl-R` read only this file and keep no store of their own.

Order that works:

```bash
cp critical/history/zsh_history ~/.zsh_history && chmod 600 ~/.zsh_history
cp ~/.zsh_history ~/.zsh_history.SAFECOPY && chmod 400 ~/.zsh_history.SAFECOPY
cp critical/history/bash_history ~/.bash_history
mkdir -p ~/.local/share/zoxide && cp -a critical/history/zoxide/db.zo ~/.local/share/zoxide/
mkdir -p ~/.ipython && cp -a critical/history/ipython/profile_default ~/.ipython/
```

The mode-400 spare is the whole safety net. Make it before zsh ever runs.

`critical/history/` carries the same nested-copy fossils (`zoxide/zoxide/`,
`ipython/.ipython/`) — use the top-level ones, they are identical or fuller.

The current `.zshrc-linux` in dotfiles already has the fix
(`HISTSIZE=1000000`, dedup `unsetopt`), so as long as you restore dotfiles from
git you are safe. If you ever restore an older `.zshrc`, edit it **before**
opening a terminal.

Once zsh does run it rewrites the file in `EXTENDED_HISTORY` format, adding
timestamps to legacy lines and normalising `\:q` to `:q`. That is expected and
lossless — diff against `.SAFECOPY` with timestamps stripped to confirm.

---

## 4. Dotfiles

```bash
git clone git@github.com:aidiaz/dotfiles.git ~/dotfiles
cd ~/dotfiles
git apply ~/restore/critical/config/dotfiles.uncommitted.patch   # 3 files
./setup.sh
```

Apply the patch **before** hand-editing anything in the repo — its hunks are
line-addressed and any earlier edit shifts them.

`setup.sh` now handles what had to be fixed by hand during this restore: uv,
wezterm symlinks, TPM plugin installation, and the tmux systemd unit. See
"What setup.sh used to get wrong" below.

---

## 5. Packages

**Do not run the backup's Step 5.** It says:

```
sudo cp -a critical/system/apt-sources.list.d/* /etc/apt/sources.list.d/
```

On 24.04+ that path *is* where `ubuntu.sources` lives, and the backed-up copy
reads `Suites: noble noble-updates noble-backports`. Copying it onto a newer
release replaces your base repositories with the previous release's and the next
`apt upgrade` starts pulling the wrong packages. Additionally 9 of the
referenced keyrings under `/etc/apt/keyrings` and `/usr/share/keyrings` were
never backed up, so those repos would fail with `NO_PUBKEY` anyway.

Use `critical/manifests/apt-manual.txt` as a **shopping list**, not a script.
Check availability first — package names drift between releases:

```bash
while read -r p; do
  [ -z "$p" ] && continue
  c=$(apt-cache policy "$p" 2>/dev/null | awk '/Candidate:/{print $2}')
  [ -n "$c" ] && [ "$c" != "(none)" ] || echo "UNAVAILABLE: $p"
done < critical/manifests/apt-manual.txt
```

`xargs -a ... apt install -y` aborts the entire batch on the first missing
package, which is why the loop above exists.

Third-party repos should be re-added from upstream so you get the current
suite *and* the current key. Check whether the vendor publishes for your
release before falling back to the previous one:

```bash
curl -sI https://pkgs.tailscale.com/stable/ubuntu/<codename>.noarmor.gpg | head -1
```

Some entries in the backed-up sources are release-agnostic and restore
verbatim — `wezterm.list` (`apt.fury.io/wez/ * *`), brave, chrome, vscode,
nodesource. The ones pinned to a codename (docker, tailscale, the PPAs) need
rewriting. `cuda-*-local.list` refers to a local `.deb` repo that no longer
exists — drop it and install CUDA from the release's own repo.

---

## 6. developer/

**It IS in the backup**, despite every backup doc insisting it was excluded.
Two archives: `developer-full` (3.5 GB) and `developer-at-risk` (250 MB). The
at-risk one is a **strict subset** — zero unique paths — so restore only
`developer-full`.

```bash
zstd -dc developer-full.tar.zst | tar -C ~ -xf -   # prefix is developer/
```

(`developer-at-risk` has *no* prefix; it would need `-C ~/developer`.)

Remove any stub first. `dotfiles/.claude/skills/install.sh` creates
`~/developer/<project>/.claude/skills` symlinks, and extracting a tar over an
existing symlink can write *through* it into your dotfiles repo.

72 projects, ~5.6 GB. The original tree was ~20 GB — the difference is
`node_modules` and `.venv`, which are excluded by design. **Every Python
project will look broken in nvim until its venv exists**: basedpyright falls
back to system python, no third-party import resolves, and you get a wall of
red. That is not a broken editor. `uv sync` per project fixes it.

Verify git state against the recorded manifest:

```bash
tail -n +2 ~/restore/critical/manifests/developer-git-state.txt | while read -r repo d u rem; do
  git -C ~/developer/$repo status --porcelain 2>/dev/null | wc -l
done
```

Unpushed commit counts should match exactly. Dirty counts drift by a few in
both directions — the archive excluded some untracked files, which also changes
how git collapses untracked directories. All differences observed were `??`
entries; no tracked modification was lost.

Four repos have **no remote at all** (`glue-system`, `reports-hub`,
`elab-mcp`, `reports-and-alerts`) — for those this backup is the only copy.

---

## 7. Personal data (tiers 1–2)

All archives are `$HOME`-relative: `tar -C ~ -xf -`.

```
t1-documents   Documents
t1-media       Pictures, Videos, backgrounds
t1-work        process_records (2.8G), zip_photos (2.9G), remote (890M)
t2-tools       .ansible, Postman, VirtualBox/Speckle/cura configs
t2-ai-bulk     .local/share/{claude,kilo,opencode}
t2-editors     .config/Code, .vscode, .config/obsidian, .local/share/{nvim,zinit}
t2-browsers    .config/BraveSoftware, .config/google-chrome
```

**Tier ordering bites here.** `t2-ai-bulk` ships `.local/share/` including a
*staler* `zoxide/db.zo` (19 entries) that overwrites the tier-0 copy (90
entries). The backup's runbook puts tier 10 after tier 3 and never mentions it.
Re-copy the tier-0 database afterwards:

```bash
cp ~/restore/critical/history/zoxide/db.zo ~/.local/share/zoxide/db.zo
```

`.ipython` and `recently-used.xbel` do not collide.

**Browsers must be fully quit before extracting** — restoring over a live
profile corrupts it. Verify via `/proc` rather than `pgrep`, which happily
matches its own command line:

```bash
for e in /proc/*/exe; do readlink "$e" 2>/dev/null; done | grep -iE 'brave|chrome|code'
```

Park the fresh profile rather than deleting it, then extract just what you want:

```bash
mv ~/.config/BraveSoftware ~/.pre-restore-backup/BraveSoftware-fresh
zstd -dc t2-browsers.tar.zst | tar -C ~ -xf - '.config/BraveSoftware'
```

Saved passwords are encrypted against the GNOME login keyring, which comes back
in `t2-ai-bulk` as `~/.local/share/keyrings/login.keyring`. If this machine's
login password matches the old one they decrypt silently; if not, GNOME prompts
for the **old** password. Do not click Deny — that creates a fresh empty keyring
and the passwords become unrecoverable.

If a browser is signed in with **sync already enabled**, the archived profile is
usually the worse copy: sync has already restored bookmarks, passwords, history
and extensions, and overwriting it with a days-old snapshot risks pushing stale
state upstream. The archive only adds session cookies and local extension
storage. Decide per browser.

---

## 8. Agents

Order matters — the symlinks must find their targets:

1. `~/dotfiles/.claude/skills/install.sh` (run by `setup.sh`) — tracked skills
2. `dot-agents.tar` → `~/.agents` — the untracked skills those links point at
3. `developer/agent-skills` — restored in step 6

`critical/agents/SHA256SUMS.txt` verifies the 18 inner archives before you
unpack anything.

```bash
cd ~/restore/critical/agents
sha256sum -c SHA256SUMS.txt | grep -v ': OK$'
zstd -dc dot-agents.tar.zst | tar -C ~ -xf -
for f in tool-*.tar.zst; do zstd -dc "$f" | tar -C ~ -xf -; done
for f in cfg-*.tar.zst;  do zstd -dc "$f" | tar -C ~/.config -xf -; done
```

**`claude-config.tar` and `claude-projects.tar` will damage a running Claude
Code session.** Do these from a plain terminal with Claude Code closed, or
accept re-authenticating:

- `claude-config.tar` contains `.claude/` **including `.credentials.json`**.
  Copying it over a live session replaces your current token with the old
  machine's and you must `/login` again.
- It also contains `.claude.json` at the top level. Do **not** overwrite —
  **merge**. The backup has 72 project entries with per-project MCP servers
  (vera → playwright/metabase/erp/erp-staging/erp-local, chipax, discrawl-mcp,
  erp-mcp, sbf-erp, cambium); a fresh install has ~3. Take the backup as the
  base and overlay the live file's auth/session keys and its `projects` entries.
- `claude-projects.tar` contains `.claude/projects/-home-aidiaz/memory/MEMORY.md`
  and will overwrite the index. Stage it elsewhere, then reconcile both memory
  indexes by hand.

MCP server commands reference paths under `developer/`; with step 6 done they
resolve without editing, contrary to the backup docs.

---

## 9. System configuration

Only the parts worth restoring:

**Ethernet profiles** — `critical/system/netplan/` holds NetworkManager
profiles rendered into netplan (on 24.04+ `/etc/NetworkManager/system-connections/`
is empty; the real config is here). Six are wired: static IPs for USB-Ethernet
adapters on the machine networks, jumbo MTUs (9152/9156), wake-on-LAN.

```bash
sudo cp /path/to/90-NM-*.yaml /etc/netplan/
sudo chmod 600 /etc/netplan/90-NM-*.yaml && sudo chown root:root /etc/netplan/90-NM-*.yaml
sudo netplan apply
```

The `enx*` interface names derive from each adapter's MAC, so those profiles sit
inert until the matching dongle is plugged in, then activate automatically.
Check for UUID collisions with the live connection before copying. `netplan
apply` briefly drops WiFi — NetworkManager reconnects on its own; `ip -br addr`
run immediately after will look alarming and be wrong.

Note two adapters are configured with the **same** static IP on 192.168.100.x —
fine as long as only one is attached at a time, and worth knowing if that
subnet also matches the WiFi you are on.

**tmux at login** — `setup.sh` writes the unit now. The version in the backup
used `Type=forking`, which does not work: `tmux new-session -d` forks and exits,
systemd sees no main process, marks the unit dead and runs its own `ExecStop`,
killing the server it just started. Use `Type=oneshot` + `RemainAfterExit=yes`.

**Hostname**

```bash
sudo hostnamectl set-hostname fabtech-02
sudo sed -i 's/^127\.0\.1\.1.*/127.0.1.1 fabtech-02/' /etc/hosts
```

Do this **before** joining Tailscale — the node registers under the current
hostname. The old node key is not portable; `sudo tailscale up` makes a new
device, so remove the stale entry in the admin console to avoid a `-1` suffix.

---

## What setup.sh used to get wrong

Fixed in the repo; listed so the symptoms are recognisable if they resurface.

| Symptom | Cause |
|---|---|
| Script aborts before creating any symlinks | Installed `python3.12-venv`, gone in newer releases. The guard was `command_exists python3.12-venv`, which is never a command, so it always tried. With `set -e` the failed apt aborted everything. Now `dpkg -s python3-venv`. |
| Node silently downgraded to v20 | NodeSource block triggered on anything not matching `v20.*`. Now compares major `>= 20`. |
| wezterm config missing | `wezterm/` sat in the repo unreferenced by `setup.sh` — no symlink, no install. |
| tmux shows a default green status bar | TPM was cloned but plugins never installed; needed a manual `prefix + I`. |
| tmux server dies right after login | `Type=forking` unit, above. |

Two more that are **not** setup.sh's fault:

- **tmux bar still green after plugins install.** `dreamsofcode-io/catppuccin-tmux`
  sets `status-bg`, which tmux folded into `status-style` back in 2.9. Modern
  tmux *accepts* the option and ignores it — no error. `tmux.conf` now sets
  `status-style` explicitly after `run tpm`.
- **wezterm title bar looks foreign.** On Wayland wezterm draws its own
  client-side decorations that ignore the GTK theme. `enable_wayland = false`
  runs it under XWayland so the compositor draws a native frame.
  `window_decorations = "RESIZE"` (no title bar at all) was correct under i3 and
  wrong under GNOME.

---

## What the backup's own docs get wrong

1. **`developer/` is excluded.** It is not — two archives, added after the docs
   were written. `verify-no-developer.sh` either never ran or did not pass. The
   whole §0 cascade about 5 dangling skills and missing compose files is void:
   the skills and all 65 compose files come back.
2. **Step 5's apt source copy.** Overwrites your base repos with the previous
   release's. Never run it.
3. **Step 2's `cp -a src dst`.** Nests into existing directories.
4. **"129 archives."** 117 were uploaded; 129 counted pre-consolidation.
5. **"5 bench backup crons failing silently."** Mixed. At least one bench
   succeeds every 6 hours — and its dumps rode along inside `developer/`, so
   Frappe site data *is* recoverable via `bench restore` even though TRIAGE
   says site data was not captured without `--with-data`.
6. **"a GPG keyring."** Empty keybox; only a gpg-agent SSH key.
7. **Tier ordering.** Tier 2 clobbers tier 0's zoxide database.

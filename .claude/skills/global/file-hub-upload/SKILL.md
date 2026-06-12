---
name: file-hub-upload
description: Upload local files to the team file hub (dufs on sbf-server, tailnet-only, port 5000). Use whenever the user wants to send, upload, push, or share a file to the file hub, the hub, or sbf-server:5000 — e.g. "send report.html to the hub under reports/", "upload this to the file hub", "push these results to sbf-server:5000/qc".
---

# Upload files to the team file hub

The hub is dufs serving `/data/file-hub` on sbf-server, reachable only over
the tailnet (no auth — access is gated by tailnet membership):

```
BASE=http://sbf-server.taile191cc.ts.net:5000
```

## Upload

One curl per file, HTTP PUT:

```sh
curl -fsS -T <local-file> "$BASE/<remote-path>" -o /dev/null -w "%{http_code}\n"
```

Path rules:
- Remote path ending in `/` keeps the local basename:
  `-T report.html "$BASE/reports/"` lands at `/reports/report.html`.
- Otherwise the last segment is the destination filename (rename on upload).

For several files into the same directory, loop over them with the
trailing-slash form.

## Errors

The user provides a correct, existing destination path. Do NOT try to create
directories, retry, or work around failures — if curl fails, return the error
output to the user verbatim and stop. For context when reporting: dufs does
not auto-create parent directories, so a 404 on PUT usually means the remote
directory does not exist; a connection failure usually means tailscale is
down on this machine.

## After upload

Report the shareable URL: `$BASE/<remote-path>`. HTML files render inline in
the browser — that is the hub's purpose — so hand the URL straight to the
user. No verification fetch needed unless the user asks.

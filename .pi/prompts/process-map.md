---
description: Map a process -> challenge it -> write the SOP. ops-analyst, critic, runbook-author.
---
Use the subagent tool with the chain parameter to execute this workflow:

1. First, use the "ops-analyst" agent to map the process end-to-end: $@
2. Then, use the "critic" agent to red-team the process map from the previous step (use {previous} placeholder)
3. Finally, use the "runbook-author" agent to write an ops-ready runbook incorporating the critique (use {previous} placeholder)

Execute this as a chain, passing output between steps via {previous}.

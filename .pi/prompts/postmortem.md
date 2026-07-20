---
description: Incident -> blameless postmortem -> red-team -> preventive runbook.
---
Use the subagent tool with the chain parameter to execute this workflow:

1. First, use the "incident-reviewer" agent to run a blameless postmortem on: $@
2. Then, use the "critic" agent to red-team the root-cause analysis from the previous step (use {previous} placeholder)
3. Finally, use the "runbook-author" agent to write a preventive runbook from the postmortem + critique (use {previous} placeholder)

Execute this as a chain, passing output between steps via {previous}.

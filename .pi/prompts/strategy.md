---
description: Hard strategic question -> analysis -> framing -> red-team. business-analyst, strategy-coach, critic.
---
Use the subagent tool with the chain parameter to execute this workflow:

1. First, use the "business-analyst" agent to frame the market/business for: $@
2. Then, use the "strategy-coach" agent to surface options and stress-test assumptions from the previous step (use {previous} placeholder)
3. Finally, use the "critic" agent to red-team the strategic framing from the previous step (use {previous} placeholder)

Execute this as a chain, passing output between steps via {previous}.

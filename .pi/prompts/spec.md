---
description: Idea -> PRD -> engineering plan. product-analyst, prd-writer, eng-planner. Hands off to code without implementing.
---
Use the subagent tool with the chain parameter to execute this workflow:

1. First, use the "product-analyst" agent to analyze: $@
2. Then, use the "prd-writer" agent to write a PRD from the previous step (use {previous} placeholder)
3. Finally, use the "eng-planner" agent to produce an implementation plan from the PRD (use {previous} placeholder)

Execute this as a chain, passing output between steps via {previous}. Do NOT implement - return the plan.

---
description: Rough idea -> pressure-tested -> PRD file. product-analyst dissects, critic red-teams, prd-writer writes the doc.
---
Use the subagent tool with the chain parameter to execute this workflow:

1. First, use the "product-analyst" agent to dissect the opportunity: $@
2. Then, use the "critic" agent to red-team the analysis from the previous step (use {previous} placeholder)
3. Finally, use the "prd-writer" agent to write a PRD that incorporates the critique from the previous step (use {previous} placeholder)

Execute this as a chain, passing output between steps via {previous}.

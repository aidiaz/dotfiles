---
description: Full build loop: scout -> planner -> implementer -> reviewer. Uses the project's own quality gates.
---
Use the subagent tool with the chain parameter to execute this workflow:

1. First, use the "eng-scout" agent to find all code relevant to: $@
2. Then, use the "eng-planner" agent to create an implementation plan for "$@" using the context from the previous step (use {previous} placeholder)
3. Then, use the "eng-implementer" agent to implement the plan from the previous step (use {previous} placeholder)
4. Finally, use the "eng-reviewer" agent to review the implementation from the previous step (use {previous} placeholder)

Execute this as a chain, passing output between steps via {previous}.

---
description: Safe refactor: scout, then characterize with tests first, then implement, then review.
---
Use the subagent tool with the chain parameter to execute this workflow:

1. First, use the "eng-scout" agent to map the code relevant to: $@
2. Then, use the "eng-test-author" agent to add characterization tests pinning current behavior, using the scout's context (use {previous} placeholder)
3. Then, use the "eng-implementer" agent to refactor per the request "$@", keeping the characterization tests green (use {previous} placeholder)
4. Finally, use the "eng-reviewer" agent to review the refactor from the previous step (use {previous} placeholder)

Execute this as a chain, passing output between steps via {previous}.

---
description: Summarize the current autoresearch session
allowed-tools: ["Bash(.claude/scripts/summarize-session.sh:*)"]
---

# Autoresearch Status

Run:

```!
".claude/scripts/summarize-session.sh"
```

Then inspect the latest entries in `autoresearch.jsonl`, `autoresearch.md`, and `autoresearch.ideas.md` if they exist, and summarize:

- current objective
- baseline and best metric
- kept, discarded, crashed counts
- latest promising direction
- latest dead end

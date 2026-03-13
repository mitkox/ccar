---
description: Cancel the active autoresearch loop for this project
allowed-tools: ["Bash(.claude/scripts/setup-autoresearch.sh:*)"]
---

# Cancel Autoresearch

```!
".claude/scripts/setup-autoresearch.sh" --cancel
```

If an autoresearch session log exists, summarize the current best result and the latest dead ends for the user.

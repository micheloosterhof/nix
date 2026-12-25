---
name: retro
description: Retrospective on an agent session - turns its incidents into changes to the agent's environment (checks, tools, docs, rules), not to the code. Load when Michel asks for a retro or retrospective.
---

# Retro

A retro looks at one session and asks what in the environment would have
stopped its incidents. The result is a ranked proposal list. Implement
nothing until Michel picks.

## Steps

1. **Collect incidents from the transcript.** Give the whole transcript to a
   fresh subagent, so the list does not depend on your memory of the
   session; read it yourself only when no subagent is available. Read all of
   it, including the part before any compaction (Claude Code keeps it at
   `~/.claude/projects/<project-dir>/<session-id>.jsonl`; Antigravity CLI
   keeps it at
   `~/.gemini/antigravity-cli/brain/<conversation-id>/.system_generated/logs/transcript.jsonl`).
   Default to the current session. An *incident* is:
   - a mistake by the agent or a tool, or work that had to be redone
   - a denied or blocked tool call
   - an expensive or wasted tool call
   - a fact that took long to find, or that the user had to supply although
     the environment could have
   Each incident carries its evidence: the quote or tool call. Done when
   every incident has evidence and you have checked a sample of the
   subagent's evidence against the transcript.

2. **Drop what is already known.** Check each incident against the backlog
   (IDEAS.md here), agent memory, and the existing checks (`make lint`,
   tests, hooks). Drop incidents already filed. A check that exists but did
   not fire stays in: that is the finding.

3. **Choose a device.** For each incident pick the strongest rung of the
   poka-yoke ladder that fits (see rule-authoring): eliminate the cause,
   prevent it, make the right way the easy way, detect it, limit the damage.
   A prose rule is the last rung; propose one only with the reason no device
   works. "No change" is a valid answer for a one-off mistake.

4. **Present.** One list, ranked by what the incident cost. Each entry: a
   short handle Michel can pick by, the evidence, the device and its rung,
   and the cost of the device. End with one line naming what step 2
   dropped.

5. **Record the outcome.** After Michel picks, file the items worth keeping
   but not picked in the backlog, and note in memory what was picked, so the
   next retro drops them in step 2.

# growing_history_step2_cache_miss

This is the run that found why step 2 of a growing history reuses only the system prompt and tools from the cache: Claude Code's environment note has a different shape at step 1 than from step 2 on. Run on 28 Nov 2026, Claude Code 2.1.326, against the stand-in API. Experiment 33 in [experimental-results.md](../experimental-results.md). Experiment 37, in [`../claude_code_note_placement/`](../claude_code_note_placement/), finds the reason and a fix.

| files | what they are |
|---|---|
| `base.json` | the scenario without stdin lines |
| `step1.json`, `step2.json`, `step3.json` | steps 1 to 3 of one history |
| `out1.jsonl` to `out3.jsonl` | claude's stdout for each |
| `api.jsonl` | every request body, in order |
| `req1.json`, `req2.json` | the step 1 and step 2 requests, pulled out |
| `env1.txt`, `env2.txt` | the environment note at step 1, ending with the tokens and date lines, and at step 2, without them |

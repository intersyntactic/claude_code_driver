# claude_code_note_placement

This finds where Claude Code puts its two system notes, which explains why step 2 of a driver conversation reuses only the system prompt and tools from step 1's prompt cache, and tests a fix. Run on 29 Nov 2026, Claude Code 2.1.326, against the stand-in API. Experiment 37 in [experimental-results.md](../experimental-results.md).

Claude Code adds two `role: "system"` messages inside `messages`:

- the environment note goes right after the first user message;
- the tokens-left and date note goes right after the last user message, the one being answered.

When the first and last user messages are the same message, as at step 1 of a plain conversation, the two notes are adjacent and merge into one block. From step 2 on they're apart, so step 2's second message differs from step 1's.

## Cases

Each `raw/<case>.json` is a scenario for [`../probes/bin/replay_scenario.dart`](../probes/bin/replay_scenario.dart): `base.json` plus stdin lines. `raw/<tag>.api.jsonl` holds the request bodies the stand-in API logged.

| case | stdin lines | result |
|---|---|---|
| s1 / s2 | u1 / u1 (no query), a1, u2 | the notes merge at step 1 and are apart at step 2, so message 1 differs |
| l1 / l2 | a lead user message first | the lead merges with u1 into one message: no fix |
| p1 / p2 | a lead user message plus an assistant reply first | the notes are apart from step 1 on; system, tools and messages 0–3 are byte-identical |
| e1 / e2 | s1 / s2 with `CLAUDE_CODE_TOTAL_TOKENS_REMINDER=off` | the tokens line is gone, but the date still merges at step 1 |

## Running

```sh
./run.sh <case> <tag> [ENV=VALUE ...]
```

This starts the stand-in API on port 18756, replays `raw/<case>.json` with `STEP=1`, and stops the API afterwards. Output goes to a folder under the system temp directory (or OUT), never to `raw/`. The working folder is outside any git repository, as in the recorded runs, because Claude Code's environment note reports both the folder and whether it's a repository. The `ENV=VALUE` pairs reach claude through `PASS_ENV`. Check `lsof -i :18756` afterwards.

To compare two requests:

```sh
jq '.body|fromjson|.messages' <out>/<tag>.api.jsonl
```

The stand-in API can't report cache hits. On 30 Nov the same scenarios were replayed against the real API (no PORT, a seat's setup token in T); the outputs are `raw/real_<case>.out.jsonl`. With the opening pair, step 2 read 790 from the cache and wrote 56; without it, step 2 read 0. Read the numbers from each output's `message_start` usage.

## What it costs

The split happens once per conversation: from step 2 on, the environment note stays apart, so steps 2, 3 and onward match each other. Each conversation re-writes its first user message and the environment note once, a few hundred tokens at a one-sentence opening. The fix isn't built. That cost is small next to a cache that lasts an hour on a seat, and the opening pair would show the model an exchange that never happened. Experiment 37 in [experimental-results.md](../experimental-results.md) has the evidence.

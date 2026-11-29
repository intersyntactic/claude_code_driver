# long_history_lockstep_scale

This tests whether a long history written in lockstep reaches the API intact. A 50-round history of 201 stdin lines did. Run on 25 Nov 2026, Claude Code 2.1.326, against the stand-in API. Experiment 26 in [experimental-results.md](../experimental-results.md).

| files | what they are |
|---|---|
| `long50.json` | the scenario: 201 lines |
| `out_long50.jsonl` | claude's stdout: exactly 100 acknowledgements, then the reply |
| `api_long50.log` | the request body |
| `sent.json`, `wire.json` | the messages as sent, and as the API received them. They're byte-identical: `cmp raw/sent.json raw/wire.json` |

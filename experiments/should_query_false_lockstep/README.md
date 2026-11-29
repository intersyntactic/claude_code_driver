# should_query_false_lockstep

This tests whether a history can be written to Claude Code's stdin as `shouldQuery: false` lines, with only the last line asking the model. It can, if each line is written only after the previous one is acknowledged. Run on 25 Nov 2026, Claude Code 2.1.325, against the stand-in API. Experiment 24 in [experimental-results.md](../experimental-results.md).

The probe is [`../probes/bin/replay_scenario.dart`](../probes/bin/replay_scenario.dart). Each `<case>.json` is a scenario, `out_<case>.jsonl` is claude's stdout, and `api_<case>.log` holds the request bodies.

| case | how the lines were written | what the API saw |
|---|---|---|
| `e1`, `e1b`, `e1d` | without `shouldQuery` | order broken; a tool result replaced by "[Tool result missing due to internal error]" |
| `e2`, `e2b` | with `shouldQuery: false`, all at once | the user turns queued and merged at the end |
| `se2`, `se2b` | with `shouldQuery: false`, `STEP=1` (wait for each acknowledgement) | the right order: `user, system(environment), assistant, user, assistant, user, system(tokens)` |

- `sq.txt` holds the byte offsets of "shouldQuery" in the binary, where the flag was found.
- `summ.sh` is the summary script used at the time. It's kept as a record, so its paths are the old ones.

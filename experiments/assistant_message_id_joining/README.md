# assistant_message_id_joining

Claude Code joins assistant messages that share a message id. Version 2.1.112 treats "no id" as a shared id, so a history written without ids reaches the API with its assistant turns joined into one. Run on 25 Nov 2026 on Claude Code 2.1.112, with 2.1.326 to compare, against the stand-in API. Experiment 25 in [experimental-results.md](../experimental-results.md).

| files | what they are |
|---|---|
| `long5.json` | a 21-line history with no assistant ids (a scenario for [`../probes/bin/replay_scenario.dart`](../probes/bin/replay_scenario.dart)) |
| `l112.jsonl`, `api_l112.log` | 2.1.112: stdout and request. The five assistant turns arrive as one |
| `out_long5.jsonl`, `api_long5.log` | 2.1.326: stdout and request. The turns stay apart |
| `out_old.jsonl`, `api_old.log` | an earlier 2.1.112 run. It also shows that version's environment note, a `<system-reminder>` at the front of the first user message |

With the fix, an id of `msg_turn_<i>` on every assistant message, the contract test passes on 2.1.112; see [`../contract_test_runs/`](../contract_test_runs/).

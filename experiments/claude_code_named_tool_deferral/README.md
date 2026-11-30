# claude_code_named_tool_deferral

This asks whether claude_code_driver can give is_model_vocabulary's named tools the Anthropic shape: tools listed with `defer_loading`, plus a `tool_addition` block at the turn where they become defined. It can't, on Claude Code 2.1.326 with the driver's flags. Run on 30 Nov 2026 against the stand-in API. Experiment 38 in [experimental-results.md](../experimental-results.md).

Every run used [`../probes/bin/replay_scenario.dart`](../probes/bin/replay_scenario.dart), mostly through `../claude_code_note_placement/run.sh` with that experiment's `s1` and `s2` scenarios. `*.api.jsonl` files hold the request bodies, and `*.out.jsonl` files claude's stdout.

| files | what was tried | what Claude Code sent |
|---|---|---|
| `ts_true` | `ENABLE_TOOL_SEARCH=true`, one MCP tool | the tool in full. Only Claude Code's own `DeferredToolPlaceholder` has `defer_loading` |
| `many_true`, `many_auto` (scenario `many.json`) | 30 MCP tools, tool search `true` and `auto` | all 30 in full |
| `defer_false`, `defer_true` | `MCP_CONFIG` with `"alwaysLoad": false` on the server, tool search off and on | the tool in full |
| `meta_false`, `meta_true` | `_meta: {"anthropic/alwaysLoad": false}` on the tool | the tool in full |
| `model_claude-opus-5-5`, `model_claude-sonnet-5-5` | the same, naming Opus and Sonnet | the tool in full |
| `late` (tools `late.json`) | `notifications/tools/list_changed` from the SDK server mid-history (`LATE_TOOLS`, `LATE_AFTER=1`) | claude re-fetched `tools/list` and put `fetch_page` into `tools[]` in full, sorted first |
| `two_no`, `two_yes` | two questions in one claude (`STOP_AFTER=2`), with and without the tool joining between them | the same: in full, sorted first, no `tool_addition` |

So naming a tool mid-conversation changes `tools[]` from its first byte, and the prompt cache stops there.

`two_no` also shows the environment-note split of experiment 37 inside one live claude. At request 1 the notes are one block; at request 2 they're apart. So keeping claude alive wouldn't avoid the step-2 cache miss.

The binary has code for late tool additions sent as `tool_addition` blocks (`mcp_late_tool_additions`), and for deferral "when tool search is enabled". Under `--tools ""` there's no tool search, and nothing tried here reached that code.

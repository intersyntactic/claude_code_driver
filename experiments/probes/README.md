# claude_code_driver_probes

These are the programs the experiments use to see what Claude Code does. The package is never published. Run each program from this folder with `dart run bin/<program>.dart`.

| program | what it does |
|---|---|
| `stand_in_anthropic_api.dart <port> <log> <tool> [plain\|calls=N]` | A stand-in for the Messages API. It logs every request body and streams a canned reply: two tool calls first, then "done", or text only with `plain`. Point claude at it with `ANTHROPIC_BASE_URL`. |
| `capture_api_request.dart <dir>` | Saves each request body to `<dir>` and answers 400, so nothing reaches a model. |
| `replay_scenario.dart <scenario.json> <out.jsonl> <claude>` | Runs claude the way the driver does, writes a scenario's stdin lines (in lockstep with `STEP=1`), and stops at the reply. |
| `resume_transcript_probe.dart <port> <out> <claude…>` | Plants a `--resume` transcript with tool calls, then sends a message on stdin. |
| `sdk_mcp_server_probe.dart <port> <claude…>` | Runs claude with the SDK MCP server that this program answers, and prints every event with its time. |
| `tool_loop_through_driver.dart` | A whole tool loop through the driver against the real model. It needs a setup token in T. |

`lib/` holds what several programs share:

- `stand_in_mcp_server.dart` answers Claude Code's MCP messages for the SDK server `standin`, the way the driver answers its own.
- `probe_switches.dart` reads the on/off switches: OLD, STEP, STATUS, PERM, NOSEARCH and BIG, each on when set to 1.

These programs were cleaned up to pass the lint rules on 29 Nov 2026, after most of the runs in this folder were recorded. Replaying [`../claude_code_note_placement/`](../claude_code_note_placement/) through the cleaned programs sent the same requests as the recorded runs, apart from the working-folder path.

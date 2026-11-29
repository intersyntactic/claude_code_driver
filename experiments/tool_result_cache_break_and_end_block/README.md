# tool_result_cache_break_and_end_block

This explains why tool loops missed the prompt cache. When a message ends on a `tool_result`, the note Claude Code puts after the last message lands in the cached bytes. A fixed text block after the results keeps it out. Run on 25 Nov 2026, Claude Code 2.1.326, against the real API. Experiment 29 in [experimental-results.md](../experimental-results.md).

| files | what they are | result |
|---|---|---|
| `v2all.json`, `v2A.json`, `v2B.json` | step 1 and step 2 of a tool history | step 2 (`v2B.jsonl`) read 0, newly cached 11,151 |
| `v3A.json`, `v3B.json` | the same, with a text block after the `tool_result` | step 2 (`v3B.jsonl`) read 11,085, newly cached 48 |
| `vAr1..3.jsonl` | an identical request repeated three times | 11,117 read each time |
| `vA*`, `vB*` | more runs from the same session: claude's stdout (`.jsonl`), stand-in request logs (`.log`) and request bodies (`vAb1.json`, `vAb2.json`, `vBb.json`). Two explanations were ruled out with them, the tokens-left note and the prefix length, but which file tested which isn't recorded | |
| `st.jsonl`, `api_st.log` | a stand-in run, for the request bytes | |
| `loop.log` | through the driver | step 3 read 950 with the block, 527 without |

The block became `[end of tool results]` in driver 0.9.3, https://github.com/intersyntactic/claude_code_driver/pull/30.

# tool_turns_text_vs_real_blocks

This compares tool turns written as JSON inside text turns with real `tool_use` and `tool_result` blocks. Both made the model call the right tool every time. The text form opened with a `thinking` block in 3 of 5 runs; real blocks did in none. Run on 25 Nov 2026, Claude Code 2.1.325, against the real API with Haiku 5.5. Experiment 27 in [experimental-results.md](../experimental-results.md).

| files | what they are |
|---|---|
| `r_text.json`, `r_blocks.json` | the two scenarios |
| `r_ill.json` | a history holding a `tool_use` for a tool that wasn't offered (`web.fetch`) |
| `all.json` | the scenarios together |
| `q_text_1..5.jsonl`, `q_blocks_1..5.jsonl` | five real runs of each |
| `real_blocks.jsonl`, `real_ill.jsonl` | single real runs of the blocks form, and of the tool that wasn't offered |
| `out_illfake.jsonl`, `api_ill.log` | `r_ill.json` against the stand-in API: the `web.fetch` call reaches the API unchanged |

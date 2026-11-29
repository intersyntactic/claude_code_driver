# tokens_reminder_switch

This checks whether Claude Code's `<total_tokens>… tokens left</total_tokens>` line can be switched off, and whether that fixes the step-2 cache miss.

- `--settings '{"totalTokensReminder":"off"}'` removes the line.
- "Today's date is…" stays.
- The cache miss stays too.

Run on 25 Nov 2026, Claude Code 2.1.326, through the driver against the stand-in API. Experiment 30 in [experimental-results.md](../experimental-results.md).

| files | what they are |
|---|---|
| `wrap.sh`, `wrap2.sh`, `wrap3.sh` | the wrappers the driver ran as `claude`: `wrap` sends to a stand-in, `wrap2` sends to a stand-in with the setting, `wrap3` sends to the real API with the setting |
| `loopapi.log` | request bodies through `wrap`: the tokens line is there |
| `loopapi2.log` | request bodies through `wrap2`: no tokens line; the date three times |
| `lb.jsonl`, `lb2.json` | a request body from each, as JSON |
| `loopmsgs.jsonl`, `lm2`, `lm3` | the messages from those requests, one per line, for comparing |

The variable `CLAUDE_CODE_TOTAL_TOKENS_REMINDER=off` does the same thing; see [`../claude_code_note_placement/`](../claude_code_note_placement/).

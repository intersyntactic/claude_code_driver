# resume_transcript_repair

This tests whether tool turns can be planted in a `--resume` transcript. They can't: Claude Code repairs the transcript as it loads it. Run on 25 Nov 2026, Claude Code 2.1.325, against the stand-in API. Experiment 23 in [experimental-results.md](../experimental-results.md).

The probe is [`../probes/bin/resume_transcript_probe.dart`](../probes/bin/resume_transcript_probe.dart), run beside `stand_in_anthropic_api … plain`. `out_*` files are claude's stdout; `api_*` files are the request bodies the stand-in API logged.

| files | what was planted or sent | what Claude Code did |
|---|---|---|
| `outA.jsonl`, `apiA.log`, `apiA.out` | an assistant `tool_use` with no result; the result sent on stdin | invented `[Tool call interrupted …]` and dropped the stdin result |
| `out_text.jsonl`, `api_text.log` | a transcript ending on a user turn, then text on stdin | invented an assistant reply, "No response requested." |
| `out_empty.jsonl`, `api_empty.log` | the same, with an empty content list on stdin | the same repair |
| `out_emptystring.jsonl`, `api_emptystring.log` | the same, with an empty content string on stdin | the same repair |

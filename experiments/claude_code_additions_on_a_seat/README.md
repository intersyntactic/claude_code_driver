# claude_code_additions_on_a_seat

What the model makes of the things Claude Code adds to a call, on the real API with a seat's setup token. Also: whether `CLAUDE_CODE_SIMPLE=1` removes those additions, where `rate_limit_event` arrives, and which cache lifetime a seat gets. Run on 30 Nov 2026 with Claude Code 2.1.326 and Haiku 5.5 on seat 1, plus one Opus 5.5 call on 1 Dec. Experiment 39 in [experimental-results.md](../experimental-results.md).

Every run used [`../probes/bin/replay_scenario.dart`](../probes/bin/replay_scenario.dart). Its system prompt is the scenario's own (`You are the agent in this conversation. Reply in plain text.`). It doesn't have the driver's `aboutClaudeCode` paragraph, which was added the same day because of finding 1.

## Files

| files | what they are |
|---|---|
| `ask.json` | the scenario for base, full and simple: one `read_note` tool, and the question "what working directory, shell and operating system are you in?" |
| `base.out.jsonl` | real API. The probe stopped claude at `message_stop` |
| `full.out.jsonl` | the same scenario, run on to `result` (the probe's `STOP_AFTER` above 1) |
| `simple.out.jsonl` | the same scenario with `CLAUDE_CODE_SIMPLE=1` passed to claude: "Not logged in" |
| `quote.json`, `quote.out.jsonl` | asks the model to quote its system prompt word for word, run on to `result` |
| `opus_ask.json`, `opus.out.jsonl` | 1 Dec: `ask.json` with `claude-opus-5-5`, run on to `result` |
| `stand_in_base.api.jsonl`, `stand_in_base.out.jsonl` | the stand-in API: the request Claude Code sent, and claude's stdout |
| `stand_in_simple.api.jsonl`, `stand_in_simple.out.jsonl` | the same, with `CLAUDE_CODE_SIMPLE=1` |

The stand-in runs use a different scenario (system prompt `You are an agent. Use the tools. Never guess.`, question "Read note A and tell me what it says."). Its file wasn't kept; both are visible in the request bodies.

`WROTE` and `EXIT` lines in an `.out.jsonl` are the probe's own: how long writing stdin took, and claude's exit code (`-9`: the probe killed it).

## Results

1. **The model takes Claude Code's environment note as its own setup.** Asked where it is, Haiku named the working folder, said it wasn't a git repository, and gave the shell and OS (`base`, `full`). Opus did the same, and added that it had read this in "the environment information I was given" and hadn't checked it (`opus`).
2. **`CLAUDE_CODE_SIMPLE=1` removes every addition, and the sign-in with them.**
   - On the stand-in API, the trailing system message is still sent, but empty. The environment note, the model line, the tokens-left line and the date are all gone, and the cache mark moves onto the user message (`stand_in_simple.api.jsonl` against `stand_in_base.api.jsonl`).
   - On the real API the call fails: the assistant message is `Not logged in · Please run /login` with `error: authentication_failed`, and the `result` has `is_error: true` (`simple`). Simple mode doesn't read `CLAUDE_CODE_OAUTH_TOKEN`, so it can't be used with a seat.
3. **`rate_limit_event` comes after `message_stop` and before `result`.** It holds the five-hour and seven-day windows' use and reset times (`full`, `quote`, `opus`). A probe that stops claude at `message_stop` never sees one (`base`).
4. **A seat's cache lasts an hour.**
   - `base` wrote 825 tokens as `ephemeral_1h` and none as 5m.
   - `full` sent the same request and read those 825 from the cache, writing nothing.
   - `quote` wrote 838 as 1h, and Opus on 1 Dec wrote 799 as 1h.
   - The runs' times weren't kept, so `full`'s read doesn't show the cache outlived five minutes; only the 1h label does.
5. **Asked to quote its system prompt, the model gives three layers in order** (`quote`):
   - Claude Code's identity line, "You are a Claude agent, built on Anthropic's Claude Agent SDK.";
   - the scenario's own prompt;
   - Claude Code's additions: a line on calling tools in parallel, the environment note (with the untrusted-downloads paragraph), the model name and knowledge cutoff, the date and the tokens left.

   It then says it believes it is "Claude, an AI agent built on Anthropic's Claude Agent SDK", powered by Haiku 5.5.

## Not checked

- Whether the driver's `aboutClaudeCode` paragraph changes what the model says to the same question. No run here has it.
- Whether seat 1 is the same account as CAM's seat, so whether CAM gets the 1h cache too.
- Whether a step that ends in tool calls sends `rate_limit_event`, and when. Every run here was a plain reply. Answered in [rate_limit_event_on_tool_steps_and_refusals](../rate_limit_event_on_tool_steps_and_refusals/): it does, on the line after `message_stop`.

## Scrub

The scratchpad path, which the model also streamed across several text deltas, is `<scratchpad>`. Each run of deltas was rewritten so it still joins up to the scrubbed text; so a delta that held only part of the path is now empty. Real message and request ids are `msg_real_<n>` and `req_real_<n>`, and device ids are `<device>`. No real-API line carries an account id or email; the stand-in requests' `account_uuid` is empty.

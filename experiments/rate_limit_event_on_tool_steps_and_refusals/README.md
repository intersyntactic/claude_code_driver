# rate_limit_event_on_tool_steps_and_refusals

Where Claude Code's `rate_limit_event` comes in two cases experiment 39 didn't cover: a step that ends in a tool call, and a call refused because the seat is over its limit. Both from 3 Dec 2026. Experiment 40 in [experimental-results.md](../experimental-results.md).

## Files

| files | what they are |
|---|---|
| `tool_step.json` | the scenario: one `read_note` tool, and "Read the note named zebra and tell me what it says." |
| `tool_step.out.jsonl` | real API, seat 1, Haiku 5.5, Claude Code 2.1.331, through [`../probes/bin/replay_scenario.dart`](../probes/bin/replay_scenario.dart) with `STOP_AFTER=2`, so the probe didn't stop claude at `message_stop`. Nothing answered the permission request, so no `result` came and the probe waited on it; claude was killed by hand two days later, which is why the file has no `WROTE` or `EXIT` line. The probe now has one deadline for the whole run (`DEADLINE_SECONDS`) |
| `tv_refusal.out.jsonl` | the LG TV's seat while over its weekly limit, Claude Code 2.1.334 on aarch64, Sonnet 5.5. Run by hand by the TV's session, not through the driver or a probe |

The TV run was a plain `claude -p --input-format stream-json --output-format stream-json --verbose` with a throwaway config folder and the seat's token. It didn't use the driver's flags: its `init` offered 22 built-in tools. Its `init` line is cut down here to the version, model and counts, because the full lists name the TV's own skills, commands and plugins.

## Results

1. **On a tool-call step, `rate_limit_event` comes on the line after `message_stop`** (`tool_step`). The order is:
   - the `assistant` line with the `tool_use`;
   - the `can_use_tool` permission request;
   - `message_delta` with `stop_reason: tool_use`;
   - `message_stop`;
   - `rate_limit_event`.

   The driver stops claude as soon as it reads `message_stop` on such a step, so it never reads this event. Seat 1's windows then: five-hour 0.45 used, seven-day 0.08.
2. **A refused call sends the plan's state first, typed** (`tv_refusal`). Four lines:
   - `init`;
   - `rate_limit_event` with `status: rejected`, `rateLimitType: seven_day`, the reset time as `resetsAt`, seven-day `utilization: 1`, and `overageStatus: rejected` with `overageDisabledReason: org_level_disabled_until`;
   - an `assistant` line whose model is `<synthetic>`, with zero usage, `error: rate_limit`, `api_error: usage_limit_reached`, `api_error_status: 429`, and the same rate-limit fields under `api_error_params`. Its text is "You've hit your org's monthly spend limit · … · your weekly limit resets 10am (Australia/Melbourne)";
   - a `result` with `subtype: success` but `is_error: true`, `terminal_reason: api_error`, zero cost and `duration_api_ms: 0`.

   The text says "monthly spend limit", but the typed fields show what blocks: the seven-day window is used up, and extra usage, which the monthly cap governs, is switched off for the org.

## Not checked

- Whether every call sends a `rate_limit_event`. Five real calls recorded so far ran past `message_stop` (`full`, `quote` and `opus` in experiment 39, and both here), and all five sent one. The rest stopped at `message_stop`, or never signed in (experiment 39's `simple`).
- A refusal of a five-hour window, or of a model-specific window.

## Scrub

As in experiment 39: the scratchpad path is `<scratchpad>`, temp paths are `<tmp>/`, and real message and request ids are `msg_real_<n>` and `req_real_<n>`. No line carries an account id, an email or a token.

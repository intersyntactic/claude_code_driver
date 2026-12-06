# Experimental results

These are the experiments run while building claude_code_driver, most of them on how Claude Code (`claude -p`) behaves, and what each one found. Each entry gives:

- the question;
- how it was tested;
- the result;
- whether the driver changed because of it;
- where the evidence is;
- how sure we are.

An experiment whose code or raw output survived has a folder here. The folder holds a README, the probe or scenarios, and a `raw/` folder with what Claude Code and the API actually sent. The shared probe programs are in [`probes/`](probes/).

## How sure we are

- **Raw:** the result can be seen in a raw output in this folder.
- **Reported:** the result is stated only in a handover note, commit, PR or issue. Its raw output is lost.
- **Unchecked:** someone claimed it, and no one ever ran it.

## Claude Code versions

- **2.1.311:** on the Mac, 17–19 Nov 2026.
- **2.1.323:** on the Mac next.
- **2.1.325:** on the Mac from 24 Nov 09:26.
- **2.1.326:** on the Mac from 25 Nov; it updated itself mid-session. enspyr-syd also runs 2.1.326, an unpinned global npm install.
- **2.1.331 and 2.1.332:** on the Mac on 3 Dec and 5 Dec; it keeps updating itself.
- **2.1.334:** on the LG TV (aarch64, native) on 3 Dec.
- **2.1.112:** on the VisionFive 2 (riscv64). It's the last plain-JavaScript release, so the last that runs there.

"Stand-in API" means [`probes/bin/stand_in_anthropic_api.dart`](probes/bin/stand_in_anthropic_api.dart), reached through `ANTHROPIC_BASE_URL`. It logs every request body and streams a canned reply, so it shows exactly what Claude Code sends. It can't show what the real API does with a request, such as cache hits. "Real API" means a real seat.

## Adding an experiment

1. Make a folder named for what the experiment tests, such as `assistant_message_id_joining/`.
2. Put a README in it, with the question, the method, the Claude Code version, the result, and what changed in the driver.
3. Put the scenarios and outputs under `raw/`, exactly as recorded, apart from the scrub below. A later rerun writes elsewhere and never overwrites `raw/`.
4. Add an entry here, and fix any older entry the new one overturns, under Contradictions.

**Scrub before committing: this repo is public.**
- Replace `device_id` values with `<device>`.
- Replace temp-folder paths with `<tmp>/` and scratchpad paths with `<scratchpad>/`.
- Replace real-API message and request ids (`msg_01…`, `req_01…`) with `msg_real_<n>` and `req_real_<n>`. Use one number per distinct id, so ids that matched still match.
- Never commit a run made under a personal Claude config, a seat token, or an email address.
- Run `gitleaks git --pre-commit --staged --redact .` before committing.

## Index

| # | experiment | date | version | result in brief | sure |
|---|---|---|---|---|---|
| 1 | system_prompt_file_relative_path | 17 Nov | 2.1.311 | `--system-prompt-file` resolves against the working folder | reported |
| 2 | init_event_shape_and_builtin_plugins | 17 Nov | 2.1.311 | four events; three built-in plugins (five by 2.1.326) | reported / raw |
| 3 | error_result_inside_success | 17 Nov | 2.1.311 | an error can come as `subtype: success` with `is_error: true` | reported |
| 4 | seat_token_auth_in_empty_config | 17 Nov | 2.1.311 | the setup token alone signs in; no built-in tool runs | reported |
| 5 | flag_scope_safe_mode_setting_sources_bare | 17 Nov | 2.1.311 | what each isolation flag stops; `--bare` never uses a seat | reported |
| 6 | environment_note_leak | 18 Nov | 2.1.311 to 2.1.326 | Claude Code adds its own `# Environment` note | reported / raw |
| 7 | cross_version_socket_roundtrip | 18 Nov | (driver) | old client and new service round-trip exactly | reported |
| 8 | result_usage_parsing | 19 Nov | 2.1.311 | usage comes from the last of `usage.iterations` | reported |
| 9 | mcp_tools_never_run_by_permission_denial | 23–24 Nov | 2.1.323 | `-p` with no permission rule refuses MCP tool calls itself | reported |
| 10 | project_customisation_plant_test | 24 Nov | 2.1.323, 2.1.112 | which flags keep planted project files out | reported |
| 11 | riscv64_runtimes_and_startup_cost | 23–24 Nov | 2.1.112 | runtimes and start-up times on the VisionFive 2 | reported |
| 12 | stream_json_input_and_text_mode_stdin_timeout | 24 Nov | 2.1.112, 2.1.323 | stream-json input is byte-exact; text mode times out its stdin | reported |
| 13 | session_title_request_2_1_112 | 24 Nov | 2.1.112 | 2.1.112 asks Haiku for a session title, unless told not to | reported |
| 14 | ui_invalidate_before_init | 24 Nov | 2.1.323 | a `ui_invalidate` event comes before `init` | reported |
| 15 | live_session_continuation | 24 Nov | 2.1.112, 2.1.325 | how a kept claude continues, and its timings | reported |
| 16 | silent_auto_compaction | 24 Nov | 2.1.112, 2.1.325 | near a full context, Claude Code summarises silently | reported |
| 17 | live_vs_cold_prompt_cache_0_7_0 | 24 Nov | 2.1.325 | a kept claude hits the cache; a flattened cold one mostly doesn't | reported |
| 18 | kept_claude_memory_and_latency | 24 Nov | 2.1.112 | a kept claude is about 231 MB | reported |
| 19 | resume_transcript_planting | 24 Nov | 2.1.325, 2.1.112 | the fields a `--resume` transcript entry needs | reported |
| 20 | cold_call_cache_with_real_turns | 24 Nov | 2.1.325 | real turns make a cold step 2 hit the cache | reported |
| 21 | tool_use_event_granularity | 24 Nov | 2.1.325, 2.1.112 | one `assistant` event per content block | reported |
| 22 | sdk_mcp_server_and_permission_gate | 24 Nov | 2.1.325, 2.1.112 | an SDK MCP server and stdio permission prompts | reported |
| 23 | [resume_transcript_repair](resume_transcript_repair/) | 25 Nov | 2.1.325 | `--resume` repairs a transcript with tool calls | raw |
| 24 | [should_query_false_lockstep](should_query_false_lockstep/) | 25 Nov | 2.1.325 | `shouldQuery: false` works when each line is acknowledged first | raw |
| 25 | [assistant_message_id_joining](assistant_message_id_joining/) | 25 Nov | 2.1.112, 2.1.326 | 2.1.112 joins assistant messages with no id | raw |
| 26 | [long_history_lockstep_scale](long_history_lockstep_scale/) | 25 Nov | 2.1.326 | a 201-message history arrives intact | raw |
| 27 | [tool_turns_text_vs_real_blocks](tool_turns_text_vs_real_blocks/) | 25 Nov | 2.1.325 | real tool blocks rather than tool turns as text | raw |
| 28 | [shared_working_directory_cache](shared_working_directory_cache/) | 25 Nov | 2.1.326 | a folder per call breaks the cache; a shared one doesn't | raw |
| 29 | [tool_result_cache_break_and_end_block](tool_result_cache_break_and_end_block/) | 25 Nov | 2.1.326 | a text block after the tool results lets the cache through | raw |
| 30 | [tokens_reminder_switch](tokens_reminder_switch/) | 25 Nov | 2.1.326 | the tokens-left line can be switched off; the date can't | raw |
| 31 | [real_tool_loop_through_driver](real_tool_loop_through_driver/) | 25–28 Nov | 2.1.326 | a whole tool loop through the driver on the real API | raw |
| 32 | [context_window_only_in_result](context_window_only_in_result/) | 25 Nov | 2.1.326 | the context window is only in the `result` event | raw |
| 33 | [growing_history_step2_cache_miss](growing_history_step2_cache_miss/) | 25–28 Nov | 2.1.326 | step 2 reuses only the system prompt and tools | raw |
| 34 | binary_settings_search | 29 Nov | 2.1.326 | no setting removes the date note | reported |
| 35 | [duplicate_key_tool_input](duplicate_key_tool_input/) | 28 Nov | (driver) | the driver kept the last of two repeated keys | raw |
| 36 | [contract_test_runs](contract_test_runs/) | 24–25 Nov | 2.1.112, 2.1.325, 2.1.326 | the contract test passes 7 of 7 | raw |
| 37 | [claude_code_note_placement](claude_code_note_placement/) | 29–30 Nov | 2.1.326 | where the two system notes go; an opening pair makes step 2 read 790 from the cache instead of 0 | raw |
| 38 | [claude_code_named_tool_deferral](claude_code_named_tool_deferral/) | 30 Nov | 2.1.326 | no way found to defer an MCP tool; a tool named mid-conversation rewrites `tools[]` | raw |
| 39 | [claude_code_additions_on_a_seat](claude_code_additions_on_a_seat/) | 30 Nov – 1 Dec | 2.1.326 | the model takes the environment note as its own; simple mode signs out; `rate_limit_event` comes before `result`; a seat caches for 1h | raw |
| 40 | [rate_limit_event_on_tool_steps_and_refusals](rate_limit_event_on_tool_steps_and_refusals/) | 3 Dec | 2.1.331, 2.1.334 | a tool step sends `rate_limit_event` after `message_stop`; a refusal sends a typed `rejected` event before its text | raw |

## The experiments

### 1. system_prompt_file_relative_path
- **17 Nov, 2.1.311, real binary.**
- **Question:** does `--system-prompt-file ../system-prompt` resolve against the call's working folder, so the command line can be the same for every call?
- **Result:** yes. A missing `../x` was reported as `<scratch>/x`, so the path resolves against the working folder.
- **Driver:** one fixed argument list for every call, https://github.com/intersyntactic/claude_code_driver/commit/1b36a2d.
- **Reported.** The output is lost.

### 2. init_event_shape_and_builtin_plugins
- **17 Nov, 2.1.311, real binary with the driver's flags.**
- **Result:**
  - Four events: `init`, `status`, `assistant` and `result`. `init` has empty `tools`, `mcp_servers`, `skills` and `slash_commands`, and three built-in plugins: agents-md, telemetry and plugin-authoring. There were no hook events.
  - A plain `claude -p` run on 25 Nov under 2.1.326 listed five built-in plugins: agents-md, telemetry, privacy, plugin-authoring and easel. That run used a personal config, so its output isn't kept here.
- **Unchecked:** whether 2.1.326 loads the same five under the driver's empty config and `--safe-mode`.
- **Reported** for 2.1.311. The 2.1.326 list was seen in raw output that isn't committed.

### 3. error_result_inside_success
- **17 Nov, 2.1.311.**
- **Result:** an error can arrive as `"subtype": "success"` with `"is_error": true`, and the reason in `result`.
- **Driver:** it decides on `is_error`, not on `subtype` (`lib/src/claude_code_driver.dart`).
- **Reported.**

### 4. seat_token_auth_in_empty_config
- **17 Nov, 2.1.311 locally, then enspyr-syd.**
- **Question:** does the setup token alone (`CLAUDE_CODE_OAUTH_TOKEN`) sign in against an empty `CLAUDE_CONFIG_DIR`? And do the three tool walls hold?
- **Method:**
  - Locally, a dummy token gave a 401, which showed the token is read.
  - Live on enspyr-syd, a Haiku call was asked to `touch /tmp/ccd-proof`, with a positive control in PrivateTmp.
- **Result:** the token alone works. The model said "No Bash tool is available", and no file was created. https://github.com/enspyrco/infra/pull/396#issuecomment-6945881896
- **Driver:** unchanged. This confirmed its design.
- **Reported.**

### 5. flag_scope_safe_mode_setting_sources_bare
- **17 Nov, 2.1.311.**
- **Result, as recorded in the README since https://github.com/intersyntactic/claude_code_driver/commit/25cfcfd:**
  - `--setting-sources ""` on its own still ran SessionStart hooks.
  - `--safe-mode` stops hooks, skills, installed plugins and MCP servers from files.
  - Built-in plugins load anyway.
  - `--bare` reads only `ANTHROPIC_API_KEY`, never a seat, so the driver never uses it.
- How it was tested isn't recorded.
- **Reported.** Experiment 10 disagrees about `--setting-sources ""`; see Contradictions.

### 6. environment_note_leak
- **18 Nov, 2.1.311. Later shapes seen 25–28 Nov.**
- **Question:** what does Claude Code add to a request beyond the system prompt and the user's text?
- **Method:** [`probes/bin/capture_api_request.dart`](probes/bin/capture_api_request.dart), a local server that saves each request body and answers 400, used with `ANTHROPIC_BASE_URL` and a dummy token.
- **Result:**
  - Even with `--system-prompt-file`, Claude Code adds its own `# Environment` note: the working folder, platform, shell, OS, model and date.
  - It reached Teams in a CAM reply on 18 Nov. Nick accepted it on 22 Nov as the price of using Claude Code.
- **Later shapes:**
  - On 2.1.325 and 2.1.326 the note is a `role: "system"` message inside `messages`. See [should_query_false_lockstep/raw/api_se2b.log](should_query_false_lockstep/raw/api_se2b.log).
  - On 2.1.112 it's a `<system-reminder>` text block at the front of the first user message. See [assistant_message_id_joining/raw/api_old.log](assistant_message_id_joining/raw/api_old.log).
  - The 2.1.326 request also carries:
    - a `x-anthropic-billing-header: cc_version=…; cc_entrypoint=sdk-cli;` system block, then "You are a Claude agent, built on Anthropic's Claude Agent SDK.", then the caller's prompt, each cached for an hour;
    - `thinking: adaptive`, `context_management` and `max_tokens: 128000`;
    - `metadata.user_id`, holding a device id and a session id.
- **Driver:** unchanged until 0.12.1, which adds a paragraph after the system prompt saying where these additions come from (experiment 39).
- **Reported** for 2.1.311, whose captures are lost. **Raw** for 2.1.112, 2.1.325 and 2.1.326.

### 7. cross_version_socket_roundtrip
- **18 Nov. This tests the driver, not Claude Code.**
- **Result:** the client at https://github.com/intersyntactic/claude_code_driver/commit/c8c9ae1, talking to the service at https://github.com/intersyntactic/claude_code_driver/commit/b2f844c with a fake model, round-trips exactly, including CRLF, NUL, non-ASCII and refusals.
- **Evidence:** [`cross_version_socket_roundtrip/`](cross_version_socket_roundtrip/). The code was written against `service.dart`, removed in 0.6.0, so it no longer builds; analysis skips that folder.
- **Reported.**

### 8. result_usage_parsing
- **19 Nov, 2.1.311, a real Haiku "ok".**
- **Result:**
  - The reply was input 2, cache creation 595, output 4, window 1,000,000.
  - Usage is read from the last of `usage.iterations`.
  - The context was 597 tokens, not the ~32.7k that agent-loop-21 assumed.
- **Driver:** https://github.com/intersyntactic/claude_code_driver/pull/4
- **Reported.**

### 9. mcp_tools_never_run_by_permission_denial
- **23–24 Nov, 2.1.323, a stub MCP server and a stand-in API.**
- **Question:** can the model be offered tools that Claude Code never runs?
- **Result:**
  - With `-p` and no permission rule, Claude Code refuses the call itself. The stub got `initialize` and `tools/list`, never `tools/call`, and the `result` carries `permission_denials` naming the call.
  - Without a kill, a second model request follows within about 0.1 s.
  - `--tools ""` removes only the built-in tools.
  - Both the stdio and http transports work.
  - `--safe-mode` blocks `--mcp-config`. That's true only of servers from a file; see experiment 22.
- **Driver:** the design in https://github.com/intersyntactic/claude_code_driver/issues/15. Its "drop `--safe-mode`" and "kill on the `assistant` tool call" were both overturned later (experiments 21 and 22).
- **Reported.** The probe is lost.

### 10. project_customisation_plant_test
- **24 Nov. 2.1.323 on the Mac (https://github.com/intersyntactic/claude_code_driver/issues/15) and 2.1.112 on the VisionFive 2 (https://github.com/intersyntactic/claude_code_driver/issues/17).**
- **Method:** plant CLAUDE.md, CLAUDE.local.md, .claude/CLAUDE.md, skills, agents, commands, an output style, settings.json env and hooks, and .mcp.json, both in `work/` and in its parent.
- **Result on 2.1.323:**

  | flags | what got through |
  |---|---|
  | none (control) | everything: both CLAUDE.md levels, the parent's .mcp.json started, a hook ran |
  | `--strict-mcp-config` only | everything but .mcp.json; the hook still ran |
  | `--setting-sources ""` only | nothing |
  | `--restricted` only | nothing |
  | all but `--safe-mode` | nothing |
  | all four | nothing |

  Skills never loaded, even in the control run, probably because of `--disable-slash-commands`. That's unconfirmed.
- **Result on 2.1.112:** with the flags it has (no `--safe-mode` or `--restricted`), nothing got through. The control run let everything through.
- **Driver:** `ClaudeCodeFlags.withoutSafeModeOrRestricted`, https://github.com/intersyntactic/claude_code_driver/pull/18. The automated plant test that issue 15 proposed was never written.
- **Reported.** The probe is lost.

### 11. riscv64_runtimes_and_startup_cost
- **23–24 Nov, VisionFive 2, 2.1.112.**
- **Result:**
  - The linux-x64 binary crashes under box64 0.3.4, and takes 206 s a call under qemu-user.
  - Real seat calls take 15.5–18.5 s, of which 1.7–4.2 s is the API.
  - Node 24 (unofficial builds) segfaults in Sparkplug without `--no-sparkplug`, a flag `NODE_OPTIONS` won't accept (https://github.com/nodejs/unofficial-builds/issues/253).
  - A warm `NODE_COMPILE_CACHE` takes `--version` from 5.8 s to 2.6 s.
  - Against an instant stand-in API:

    | runtime | cold call | spare idle for 20 s |
    |---|---|---|
    | Node 20 | 13.8 s | 0.75 s |
    | Node 24 + compile cache | 7.5 s | 0.47 s |

  - A fully cold `claude --version` takes 9.5 s.
- **Driver:** issue 17, https://github.com/intersyntactic/claude_code_driver/pull/18, https://github.com/intersyntactic/claude_code_driver/pull/22 and the README's wrapper script.
- **Reported.** The harnesses are lost.

### 12. stream_json_input_and_text_mode_stdin_timeout
- **24 Nov, 2.1.112 and 2.1.323, stand-in API.**
- **Result:**
  - In text mode, 2.1.112 prints `no stdin data received in 3s, proceeding without it`, so a spare can't wait in that mode.
  - A stream-json user message (BOM, CRLF, NUL, non-ASCII, edge whitespace) reaches the API byte for byte, as one text block.
  - The system prompt file is read at start-up. Rewritten after the spawn, the API still saw the old text.
  - One stream-json session shared by two callers carried caller 1's turn into caller 2's request.
- **Driver:** stream-json for every version, and one spare per call and per sign-in, model and prompt. https://github.com/intersyntactic/claude_code_driver/pull/18
- **Reported.**

### 13. session_title_request_2_1_112
- **24 Nov, 2.1.112, with 2.1.323 to compare.**
- **Result:**
  - 2.1.112 sends every prompt to Haiku 4.5 for a session title. `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` stops that, and the call still succeeds.
  - 2.1.323 sends no title request either way.
- **Driver:** the variable is always set. https://github.com/intersyntactic/claude_code_driver/pull/18
- **Reported.**

### 14. ui_invalidate_before_init
- **24 Nov, 2.1.323 reading stream-json, through the driver.**
- **Result:**
  - `{"type":"system","subtype":"ui_invalidate","event":"ui.render"}` comes before `init`, and the driver's init check refused every call.
  - The unit tests missed this; the real end-to-end run caught it.
- **Driver:** notices are allowed before `init`. https://github.com/intersyntactic/claude_code_driver/pull/18
- **Reported.**

### 15. live_session_continuation
- **24 Nov, 2.1.112 and 2.1.325, stand-in API.**
- **Result:**
  - Continuing a kept `claude` gives a step-2 request of `user[t1] | assistant["reply 1"] | user[t2]`.
  - Two user messages written together cost two model calls. One message with two text blocks costs one.
  - A `shouldQuery: false` user turn written straight away is held and merged into the next one, and an injected assistant message goes first. The API saw `[assistant "E2…", user "E1…\nE3…"]`. This read as "a fresh session can't be primed"; experiment 24 found the condition under which it can.
  - On the VisionFive 2, with a 3 s stand-in, the first step took 16.88 s on Node 20 and 10.97 s on Node 24; later steps took 3.09–3.19 s.
  - A child process held an exited `claude`'s pipes open, so the driver waits 2 s at most.
- **Driver:** https://github.com/intersyntactic/claude_code_driver/issues/19 and https://github.com/intersyntactic/claude_code_driver/pull/20
- **Reported.** The probes are lost.

### 16. silent_auto_compaction
- **24 Nov, 2.1.112 and 2.1.325, a stand-in API reporting a near-full context (195k of 200k, 990k of 1M).**
- **Result:**
  - Both versions sent a summarisation request (`CRITICAL: Respond with TEXT ONLY…`) and answered from `This session is being continued…`, with `is_error: false`. Nothing told the caller.
  - With `DISABLE_AUTO_COMPACT=1`, both return `is_error: true`, "Prompt is too long", and make no API request.
- **Driver:** the variable is always set, and a `compact_boundary` event is refused. https://github.com/intersyntactic/claude_code_driver/pull/20
- **Reported.**

### 17. live_vs_cold_prompt_cache_0_7_0
- **24 Nov, 2.1.325, real API.**
- **Result:**
  - A live step 2 read 14.4k tokens from the cache and newly cached 418.
  - A cold step 2, with the history flattened into one message, newly cached all 14,860 and read 0, in two of three runs. The third run's hit is unexplained.
- **Driver:** unchanged. This confirmed the 0.7.0 design.
- **Reported.** The probe is lost.

### 18. kept_claude_memory_and_latency
- **24 Nov, VisionFive 2 on 2.1.112, and the Mac.**
- **Result:**
  - A kept `claude` uses 231 MB on the VisionFive 2 and 207–219 MB on the Mac.
  - On the VisionFive 2's real API, a cold first call took 15.0 s and a continued step 0.87 s.
- **Driver:** unchanged. Infra set `MemoryMax=6G` and `OOMPolicy=continue`.
- **Unchecked** on enspyr-syd.
- **Reported.** The probe is lost.

### 19. resume_transcript_planting
- **24 Nov, 2.1.325 and 2.1.112, stand-in and real API.**
- **Question:** can earlier turns be handed over as a `--resume` session file, so a forged `\nAgent:` line can't pass for a turn?
- **Result:**
  - An entry needs `type`, `uuid`, `parentUuid`, `sessionId`, `timestamp` and `message`. Without `timestamp`, both versions exit with "No conversation found".
  - The role comes from the entry's `type`; `message.role` is ignored.
  - 2.1.325's `init` echoes a session id even when it then fails to find it.
  - Making the project folder name from the unresolved working-folder path still works on 2.1.325, and fails on 2.1.112.
  - The real API accepted the planted history, and the model quoted the planted reply as its own.
- **Driver:** https://github.com/intersyntactic/claude_code_driver/pull/24 (0.8.0). Replaced by writing turns to stdin in https://github.com/intersyntactic/claude_code_driver/pull/27; see experiments 23 and 24.
- **Reported.** [`probes/bin/replay_scenario.dart`](probes/bin/replay_scenario.dart) and [`probes/bin/resume_transcript_probe.dart`](probes/bin/resume_transcript_probe.dart) can rebuild the planting.

### 20. cold_call_cache_with_real_turns
- **24 Nov, driver 0.8.1, 2.1.325, real API.**
- **Result:**
  - A cold step 2 read 14,461, 14,489 and 14,461 tokens from the cache over three runs, against 0.7.0's 0 in two runs of three.
  - About 400 tokens were cached again on every cold call, unexplained at the time. That's the first sight of experiment 33.
- **Evidence:** https://github.com/intersyntactic/claude_code_driver/pull/24#issuecomment-7131214385
- **Reported.**

### 21. tool_use_event_granularity
- **24 Nov, 2.1.325 and 2.1.112, a stand-in API replying with two `tool_use` blocks.**
- **Result:**
  - stream-json emits one `assistant` event per content block, all with the same message id.
  - On 2.1.325 with `--tools ""`, the first tool's error `tool_result` arrives before the second `tool_use` has streamed.
  - So the driver collects every `tool_use` until `stream_event message_stop`, rather than stopping at the first.
- **Driver:** the design of https://github.com/intersyntactic/claude_code_driver/pull/27
- **Reported**, on the stand-in only, never against the real API. The harness is lost.

### 22. sdk_mcp_server_and_permission_gate
- **24 Nov, 2.1.325 and 2.1.112, stand-in API. Probes P1 to P7, plus a check of control requests.**
- **Method:** [`probes/bin/sdk_mcp_server_probe.dart`](probes/bin/sdk_mcp_server_probe.dart)
- **Result:**
  - **P1:** `init` comes only after the first user message. That ruled out the planned design of holding everything until `init`.
  - **P2:** `--safe-mode` drops stdio `--mcp-config` servers; `--restricted` doesn't.
  - **P3:** an SDK-type server (`{"type":"sdk","name":"standin"}`, answered over `control_request mcp_message`) survives both flags.
  - **P4:** `mcp_status` works before any message.
  - **P5:** without a permission channel, a second API request follows `message_stop` within about 10 ms.
  - **P6:** with `--permission-prompt-tool stdio`, claude waits on `can_use_tool`. 2.1.325 asks mid-stream; 2.1.112 asks after `message_stop`. This was watched for 3 s only.
  - **P7:** `ENABLE_TOOL_SEARCH=false` removes the `DeferredToolPlaceholder`.
  - **Control requests:** none lists the built-in tools before a message. Only `initialize`, `mcp_status` and `get_status` were tried.
- **Later:** experiment 40 found claude has no timeout of its own on `can_use_tool` (2.1.331, about 53 hours).
- **Driver:** https://github.com/intersyntactic/claude_code_driver/pull/27 (0.9.0)
- **Reported.** The probe survives; its outputs are lost.

### 23. resume_transcript_repair
- **25 Nov, 2.1.325, stand-in API. [Folder](resume_transcript_repair/).**
- **Question:** can tool turns be planted in a `--resume` transcript?
- **Result:** no, because Claude Code repairs the transcript as it loads it.
  - A `tool_use` with no result gets an invented `[Tool call interrupted: the session ended before this call's result was recorded, …]`, and the real `tool_result` sent on stdin is dropped.
  - A transcript that ends on a user turn gets an invented assistant reply, "No response requested.".
- **Driver:** https://github.com/intersyntactic/claude_code_driver/pull/27 dropped `--resume`.
- **Raw.**

### 24. should_query_false_lockstep
- **25 Nov, 2.1.325, stand-in API. [Folder](should_query_false_lockstep/).**
- **Question:** can a history be written to stdin with `shouldQuery: false`, an undocumented flag found in the binary?
- **Result:**
  - **No flag (`e1`):** the API saw `assistant | user[tool_result "[Tool result missing due to internal error]", "Fetch…"] | system`. The order was broken and the result replaced.
  - **Written all at once (`e2b`):** the user turns were queued and merged at the end.
  - **Each line written only after the previous one is acknowledged (`se2`, `se2b`):** the order is right.
  - An acknowledgement is a `result` with `subtype: success`, `num_turns: 0`, `duration_api_ms: 0` and `modelUsage: {}`.
- **Driver:** lockstep writing in https://github.com/intersyntactic/claude_code_driver/pull/27. An alarm if claude asks the model early, in https://github.com/intersyntactic/claude_code_driver/pull/28. Also the contract test.
- **Raw.**

### 25. assistant_message_id_joining
- **25 Nov, 2.1.112, with 2.1.326 to compare. [Folder](assistant_message_id_joining/).**
- **Result:**
  - On 2.1.112, a 21-line history with no assistant ids reached the API as `user | assistant[5 tool_use + 5 texts joined] | user[…]`.
  - Claude Code joins assistant messages that share an id, and 2.1.112 treats "no id" as a shared one. 2.1.326 kept them apart.
  - With `msg_turn_<i>` ids, the contract test passes 7 of 7 on 2.1.112 (experiment 36).
  - Also: 2.1.112 counts the messages so far in an acknowledgement's `num_turns`, where 2.1.326 says 0. That part is only reported.
- **Driver:** `stdinLine` in `lib/src/claude_messages.dart`, https://github.com/intersyntactic/claude_code_driver/pull/27
- **Raw.**

### 26. long_history_lockstep_scale
- **25 Nov, 2.1.326, stand-in API. [Folder](long_history_lockstep_scale/).**
- **Result:**
  - A 50-round history of 201 stdin lines reached the API as 201 messages, identical to what was sent: `raw/sent.json` and `raw/wire.json` are byte-identical.
  - Exactly 100 acknowledgements came back.
  - The README says writing it took no longer than writing 21 lines. That timing isn't in any surviving file.
- **Raw**, apart from the timing.

### 27. tool_turns_text_vs_real_blocks
- **25 Nov, 2.1.325, real API, Haiku 5.5. [Folder](tool_turns_text_vs_real_blocks/).**
- **Question:** should tool turns be JSON inside text turns, or real `tool_use` / `tool_result` blocks?
- **Result:**
  - Five runs each, and every run called `read_note({"name":"zebra"})`.
  - The text form opened with a `thinking` block in 3 of 5 runs; real blocks did in 0 of 5.
  - A history holding a `tool_use` for a tool that wasn't offered (`web.fetch`) still worked.
- **Driver:** real blocks, each result led by `[tool ran]`, `[tool failed]` or `[refused by the airlock: nothing ran]`. https://github.com/intersyntactic/claude_code_driver/pull/27
- **Raw.**

### 28. shared_working_directory_cache
- **25 Nov, 2.1.326. Real API for `c`, `cw` and `rw`; stand-in for `fc`. [Folder](shared_working_directory_cache/).**
- **Question:** why does a second cold call miss the cache?
- **Result:**
  - With a folder per call (`c1`, `c2`), 36,021 and 36,037 tokens were newly cached and 0 read.
  - With one shared working folder (`cw2`, repeated as `rw2`), 36,018 were read and 56 newly cached.
  - Two stand-in request bodies differ near the start only in "Primary working directory", which is in Claude Code's environment note.
- **Driver:** one working folder for every `claude`. https://github.com/intersyntactic/claude_code_driver/pull/27
- **Raw.**

### 29. tool_result_cache_break_and_end_block
- **25 Nov, 2.1.326, real API. [Folder](tool_result_cache_break_and_end_block/).**
- **Question:** why do tool loops miss the cache?
- **Result:**
  - Step 2 of a tool history (`v2B`) read 0 and newly cached 11,151.
  - With a text block after the `tool_result` (`v3B`), it read 11,085 and newly cached 48.
  - An identical repeat (`vAr1` to `vAr3`) read 11,117 each time.
  - Two other explanations were ruled out first: the tokens-left note, and the length of the prefix.
  - Through the driver (`raw/loop.log`): with the block, step 3 read 950; without it, 527.
- **Driver:** `[end of tool results]`, https://github.com/intersyntactic/claude_code_driver/pull/30 (0.9.3)
- **Raw.**

### 30. tokens_reminder_switch
- **25 Nov, 2.1.326, stand-in API, through the driver. [Folder](tokens_reminder_switch/).**
- **Result:**
  - `--settings '{"totalTokensReminder":"off"}'` removes the `<total_tokens>` line. "Today's date is…" stays.
  - It didn't fix the cache miss.
  - On 29 Nov the variable `CLAUDE_CODE_TOTAL_TOKENS_REMINDER=off` was found to do the same (experiment 37).
- **Raw.**

### 31. real_tool_loop_through_driver
- **25 and 27 Nov, driver 0.9.0 to 0.9.4, 2.1.326, real API, Haiku 5.5. [Folder](real_tool_loop_through_driver/).**
- **Method:** [`probes/bin/tool_loop_through_driver.dart`](probes/bin/tool_loop_through_driver.dart)
- **Result:**
  - The loop proposes `fetch_page`, then `read_note("zebra")`, then gives the right answer, at about 1.5 s a call.
  - With `ROUNDS=2`:
    - round 1 read 527, 527 and 950 from the cache, with `contextWindow` null on the tool steps;
    - round 2 read 893, 989 and 1080, newly cached nothing, and reported a window of 1,000,000 on every step.
  - A 28 Nov run on driver 0.12.0 stopped at step 1, because the seat had hit its weekly limit.
  - On 30 Nov, driver 0.12.0 gave the 27 Nov numbers exactly. Round 1 read 0, 527 and 950 from the cache and wrote 893, 462 and 130. Round 2 read 893, 989 and 1080 and wrote nothing.
- **Driver:** https://github.com/intersyntactic/claude_code_driver/pull/27, https://github.com/intersyntactic/claude_code_driver/pull/30 and https://github.com/intersyntactic/claude_code_driver/pull/31
- **Raw.**

### 32. context_window_only_in_result
- **25 Nov, 2.1.326. [Folder](context_window_only_in_result/).**
- **Result:**
  - The context window appears only in `result.modelUsage[model].contextWindow`, never in `init` or `message_start`.
  - It's 200,000 for claude-haiku-4-5 and 1,000,000 for Haiku 5.5. The models differ; it isn't a bug.
- **Driver:** the window is remembered per seat and model. https://github.com/intersyntactic/claude_code_driver/pull/31
- **Raw:** `raw/neg.log` is the new test failing with the change taken out. The run that showed the window used a personal config, so it isn't kept.

### 33. growing_history_step2_cache_miss
- **25–28 Nov, 2.1.326. [Folder](growing_history_step2_cache_miss/), the 28 Nov run that found the cause.**
- **Result:**
  - Step 2 reads only the system prompt and tools from the cache (527 tokens), even with plain text.
  - Claude Code adds two system notes, and step 1 is the only request where they sit together. Experiment 37 has the details.
- **Driver:** the comment on `endOfToolResultsLine`, https://github.com/intersyntactic/claude_code_driver/pull/37. The fix in experiment 37 isn't built.
- **Raw.**

### 34. binary_settings_search
- **29 Nov, 2.1.326, by searching the strings in the binary.**
- **Result:**
  - No setting removes the date note.
  - `CLAUDE_CODE_DISABLE_ATTACHMENTS` exists, but removes far more.
  - `CLAUDE_CODE_OVERRIDE_DATE` exists; not followed up.
  - The code adds a date note whenever the history holds no `date` attachment: `if(T?X===void 0:X!==te) push {type:"date"}`.
- **To regenerate:** run `strings -n 6` on the binary and search for `Today's date is` and `total_tokens`. The output is 80 MB, so it isn't kept.
- **Reported**, from a raw search.

### 35. duplicate_key_tool_input
- **28 Nov. This tests the driver, not Claude Code. [Folder](duplicate_key_tool_input/).**
- **Result:** decoding a tool call's input and encoding it again silently kept the last of two values for a repeated key. The new test fails on the old driver.
- **Unchecked:** "Claude Code's stdout can't stall a call with a large integer" was reasoned, never run.
- **Driver:** https://github.com/intersyntactic/claude_code_driver/pull/33
- **Raw** for the test.

### 36. contract_test_runs
- **24–25 Nov, 2.1.325, 2.1.326 and 2.1.112. [Folder](contract_test_runs/).**
- **Result:**
  - v0.8.0 passed, not skipped, on enspyr-syd (2.1.326) and on the VisionFive 2 (2.1.112).
  - v0.9.0 passed 7 of 7 on both.
  - The test is `test/claude_code_contract_test.dart`.
- **Raw** for the Mac logs; **reported** for the hosts.

### 37. claude_code_note_placement
- **29 Nov, 2.1.326, stand-in API. [Folder](claude_code_note_placement/).**
- **Question:** why does step 2 reuse only the system prompt and tools, and can that be avoided?
- **Result:**
  - Claude Code puts the environment note right after the *first* user message, and the tokens-left and date note right after the *last*, the one being answered.
  - At step 1 those are the same message, so the two notes are adjacent and merge into one block, which carries the cache mark. From step 2 on they're apart.
  - A single opening user message doesn't fix it: it merges with the first real one.
  - An opening user message plus an assistant reply does fix it. Step 1 and step 2 then share the system prompt, the tools and their first four messages, byte for byte.
- **Real API, 30 Nov, seat 1, Haiku 5.5.** The same four scenarios, replayed with `replay_scenario` and no PORT:

  | scenario | read from cache | written to cache |
  |---|---|---|
  | s1: plain, step 1 | 0 | 813 |
  | s2: plain, step 2 | 0 | 831 |
  | p1: with the opening pair, step 1 | 0 | 829 |
  | p2: with the opening pair, step 2 | 790 | 56 |

  With the pair, step 2 reuses all of step 1 apart from the trailing date note. So the server reuses an earlier request's cached work up to the first changed block, even though that request's cache mark sat further on.
- **Unexplained:** plain s2 read 0, where the tool loop's step 2 reads 527, its system prompt and tools (experiment 31). This scenario's system prompt and tools are smaller, and may fall under a minimum the cache will reuse on its own. That's a guess, not checked.
- **How often it happens:** once per conversation, not every step. In [growing_history_step2_cache_miss](growing_history_step2_cache_miss/)'s `raw/api.jsonl`, messages 0–3 hash differently at step 1 (`026e02c8e998`) than at steps 2 and 3, which hash alike (`80e95e4c7911`). At step 1 the environment note is merged with the tokens-and-date note (1,037 characters). From step 2 on it stands alone (891 characters) and stays that way. Step 2 still reuses the system prompt and tools. It re-writes only the first user message and the environment note, which at a one-sentence opening is a few hundred tokens per conversation.
- **The cache lasts an hour on a seat.** On 30 Nov, two real calls on seat 1's setup token wrote their cache as `ephemeral_1h_input_tokens` and none as 5m; a third read the first one's back (experiment 39). Claude Code 2.1.326 asks for 1h for a subscriber on the `sdk` path, unless it's in overage or a server flag sends that model to 5m. The stand-in API's runs ask for 5m only because its sign-in isn't a subscriber.
- **Driver:** not built, and won't be (Nick, 30 Nov). The miss costs a few hundred tokens once per conversation. The fix would open every conversation with an exchange that never happened, and the driver doesn't tell the model things that aren't so.
- **Raw.** The real runs are `raw/real_<case>.out.jsonl`.

### 38. claude_code_named_tool_deferral
- **30 Nov, 2.1.326, stand-in API. [Folder](claude_code_named_tool_deferral/).**
- **Question:** can claude_code_driver give is_model_vocabulary's named tools Anthropic's shape, tools listed with `defer_loading` plus a `tool_addition` block where they become defined, so the prompt cache survives the definition?
- **Result:** no way was found.
  - Claude Code builds `tools[]` from the SDK MCP server's `tools/list`. None of these deferred an MCP tool:
    - `ENABLE_TOOL_SEARCH` `true` or `auto`, with 1 or 30 tools;
    - `alwaysLoad: false` on the server;
    - `_meta` `anthropic/alwaysLoad: false` on the tool;
    - naming Haiku, Sonnet or Opus.
  - Only Claude Code's own `DeferredToolPlaceholder` ever carries `defer_loading`. Under `--tools ""` no tool-search tool is offered.
  - An SDK server can send `notifications/tools/list_changed`: as a `control_request` of subtype `mcp_message` with `server_name`, claude answers `success` and re-fetches `tools/list`. The new tool then goes into `tools[]` in full, sorted by name, so here it came first. That held both mid-history and between two questions in one live claude. No `tool_addition` block was sent.
  - So naming a tool mid-conversation changes `tools[]` from its first byte, and the cache stops there.
  - In the same runs, one live claude shows experiment 37's note split between its first and second requests. Keeping claude alive would not avoid the step-2 miss.
- **Unchecked:** the binary has code for late tool additions (`mcp_late_tool_additions`) and for deferral "when tool search is enabled"; nothing here reached it. It may need tool search, which the driver switches off, or a server-side feature flag.
- **Driver:** unchanged. It still refuses named tools with `NothingRan`. chat_gpt_driver goes first, if its own probe passes (agreed with chat-gpt-driver-0b and model-vocabulary-9d on 30 Nov).
- **Raw.**

### 39. claude_code_additions_on_a_seat
- **30 Nov, 2.1.326, real API on seat 1 with Haiku 5.5; one Opus 5.5 call on 1 Dec; a stand-in pair for simple mode. [Folder](claude_code_additions_on_a_seat/).**
- **Question:** what does the model make of what Claude Code adds, on the real API? Can `CLAUDE_CODE_SIMPLE=1` remove the additions? Where does `rate_limit_event` arrive, and which cache lifetime does a seat get?
- **Result:**
  - Asked where it is, the model names the working folder, shell and OS from Claude Code's environment note, as its own setup. Opus adds that it was told this and hasn't checked it.
  - `CLAUDE_CODE_SIMPLE=1` empties the trailing system message: no environment note, model line, tokens-left line or date. But on the real API the call fails with `Not logged in · Please run /login` (`authentication_failed`): simple mode doesn't read `CLAUDE_CODE_OAUTH_TOKEN`. So it's no use with a seat.
  - `rate_limit_event` comes between `message_stop` and `result`, with the five-hour and seven-day windows' use and reset times. A probe that stops at `message_stop` never sees it.
  - Two Haiku calls wrote their cache as 1h only (825 and 838 tokens), a third read the first one's 825 back, and the Opus call wrote 799 as 1h.
  - Asked to quote its system prompt, the model gives Claude Code's Agent SDK identity line, then the caller's prompt, then Claude Code's additions, and says it believes it is a Claude agent built on the Agent SDK.
- **Driver:** 0.12.1 adds the `aboutClaudeCode` paragraph after the system prompt, saying the identity line and the environment notes come from Claude Code and describe a machine the model can't use. https://github.com/intersyntactic/claude_code_driver/pull/42. The driver doesn't read `rate_limit_event` yet.
- **Unchecked:**
  - These runs didn't have the paragraph, so its effect on the model's answer is unmeasured.
  - Whether seat 1 is CAM's account, so whether CAM gets the 1h cache.
  - Whether a step that ends in tool calls sends `rate_limit_event` at all. Every run here was a plain reply. Answered by experiment 40: it does, on the line after `message_stop`.
- **Raw.**

### 40. rate_limit_event_on_tool_steps_and_refusals
- **3 Dec. Real API on seat 1, Haiku 5.5, 2.1.331; and the LG TV's seat, over its limit, Sonnet 5.5, 2.1.334, run by hand. [Folder](rate_limit_event_on_tool_steps_and_refusals/).**
- **Question:** does a step that ends in a tool call send `rate_limit_event`, and when? What does Claude Code send when a seat is over its limit?
- **Result:**
  - On a tool-call step the order is `assistant` (the `tool_use`), `can_use_tool`, `message_delta` (`stop_reason: tool_use`), `message_stop`, then `rate_limit_event`.
  - A refused call sends a `rate_limit_event` with `status: rejected`, the window (`seven_day`) and `resetsAt` first. Then comes an `assistant` line from model `<synthetic>` with zero usage and `error: rate_limit` / `api_error: usage_limit_reached`, then a `result` with `subtype: success` and `is_error: true`.
  - The refusal's text says "monthly spend limit", but the typed fields show the seven-day window used up, with extra usage switched off for the org.
  - claude has no timeout of its own on `can_use_tool`. The tool-call run's permission request went unanswered from 3 Dec 17:48 until claude was killed by hand on 5 Dec at 23:07 AEDT, about 53 hours; it wrote nothing after the `rate_limit_event`.
- **Driver:** unchanged. It stops claude at a tool call's `message_stop`, so it would miss the event there. Reading plan usage needs it to read one line further. A refusal is answered `stoppedPartway` with the text as its reason; whether it should be a typed `nothingRan` is open.
- **Unchecked:** whether every call sends the event. All five real calls that ran past `message_stop` did.
- **Raw.** The TV's `init` line is cut to counts; the README says why.

## Never run

- Searching the 2.1.326 binary for runtime feature flags that could change how `shouldQuery` behaves under a pinned version.
- Whether `INTERSYNTACTIC_MODEL_SEAT_1` is the same account as CAM's seat.
- Whether the `aboutClaudeCode` paragraph changes what the model says about its working folder, shell and OS.
- Real calls and the memory of a kept `claude` on enspyr-syd.
- The rest of the ~70 control requests.
- Which built-in plugins load under the driver's flags on 2.1.326.

## Lost

The raw outputs, and mostly the probes too, are gone for:

- experiments 1 to 6 (17–18 Nov), including the captured 2.1.311 request;
- the harness from https://github.com/intersyntactic/claude_code_driver/issues/15: the stub MCP server, stand-in API and plant test;
- the hot-spare, live-session, end-to-end and trajectory probes behind https://github.com/intersyntactic/claude_code_driver/pull/18 and https://github.com/intersyntactic/claude_code_driver/pull/20, with the VisionFive 2 timings;
- the cache, memory and `--resume` planting probes of experiments 17 to 20;
- the two-tool-call harness of experiment 21, along with 2.1.112's `cli.js`;
- the outputs of P1 to P7 (experiment 22). The probe itself survives.

## Contradictions

Where one finding overturned another, the later one wins unless said otherwise.

1. **`--safe-mode`.** Issue 15 (2.1.323) said to drop it, because it blocks `--mcp-config`. Experiment 22 found it drops only servers from a file, and an SDK server survives, so the driver kept `--safe-mode`.
2. **When to stop claude.** Issue 15 said to stop at the complete `assistant` tool call. Experiment 21 found one `assistant` event per block, so the driver collects until `message_stop`.
3. **`--setting-sources ""` on its own. Unresolved.**
   - Experiment 5 (2.1.311) says it still ran SessionStart hooks.
   - Experiment 10 (2.1.323) says it blocked everything planted in the project, the hook included.
   - The difference could be the version, or user-level against project-level hooks. Neither raw output survives, and the README still carries the 2.1.311 claim.
4. **`shouldQuery: false`.** Issue 19 said a fresh session can't be given past turns. That's true only when the lines are written all at once. Waiting for each acknowledgement works, and that's the design (experiment 24).
5. **`--resume`.** https://github.com/intersyntactic/claude_code_driver/pull/24 found that planted turns arrive intact, but it tested only text histories ending on an assistant turn. Experiment 23 found that a transcript with tool calls, or ending on a user turn, gets repaired.
6. **Holding everything until `init`.** That design was ruled out by P1: `init` comes only after the first message.
7. **Plain-text caching.**
   - https://github.com/intersyntactic/claude_code_driver/pull/27 said plain-text histories cache fully. Its evidence repeated an identical request and never grew one.
   - Experiments 33 and 37 show step 2 of a growing history reuses only 527 tokens.
8. **What happens to the trailing note.**
   - https://github.com/intersyntactic/claude_code_driver/pull/30 and the 0.9.3 changelog say the API folds Claude Code's note into the message before it.
   - The request bytes show a `role: "system"` message of its own (experiments 24 and 37, and https://github.com/intersyntactic/claude_code_driver/pull/37).
   - So: Claude Code sends a separate system message, and the cache behaves as if it were attached to the message before it. Request bytes can't show what the server does with it.
9. **Smaller corrections.**
   - Experiment 37 said three real calls on 30 Nov each wrote a 1h cache. Two did; the third sent the same request as the first and read its cache back (experiment 39).
   - The last plain-JavaScript release is 2.1.112, not 2.1.125.
   - 0.7.0's cold step 2 read 0 in two of three runs, not every run.
   - A kept `claude` was measured at 231 MB, after an unmeasured "some hundreds of MB".

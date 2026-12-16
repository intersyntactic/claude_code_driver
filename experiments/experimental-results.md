# Experimental results

These are the experiments that test claude_code_driver itself rather than Claude Code. Each entry gives the question, how it was tested, the result, what changed in the driver, where the evidence is, and how sure we are.

The experiments on how Claude Code (`claude -p`) behaves are in [claude_code_as_model's experiments](https://github.com/enspyrco/claude_code_as_model/tree/main/experiments), because claude_code_as_model is the package that runs Claude Code now. They were run while building this driver, so many of them end with a "Driver:" line linking the change they led to here.

**Numbering is shared with claude_code_as_model.** Its log holds experiments 1–6, 8–30, 32–34, 37–45 and 47–50; this one holds 7, 31, 35, 36 and 46. Numbers are never reused, because commits and PRs cite them. A new experiment takes the next number after the highest in either log.

An experiment whose code or raw output survived has a folder here, with a README and a `raw/` folder holding what was actually recorded. The one probe program left here is in [`probes/`](probes/).

## How sure we are

- **Raw:** the result can be seen in a raw output in this folder.
- **Reported:** the result is stated only in a handover note, commit, PR or issue. Its raw output is lost.
- **Unchecked:** someone claimed it, and no one ever ran it.

## Adding an experiment

Put an experiment here only if it tests the driver. One on Claude Code's behaviour goes in claude_code_as_model's log.

1. Make a folder named for what the experiment tests.
2. Put a README in it, with the question, the method, the driver and Claude Code versions, the result, and what changed in the driver.
3. Put the outputs under `raw/`, exactly as recorded, apart from the scrub below. A later rerun writes elsewhere and never overwrites `raw/`.
4. Add an entry here, under the next number after the highest in either log.

**Scrub before committing: this repo is public.**
- Replace `device_id` values with `<device>`.
- Replace temp-folder paths with `<tmp>/` and scratchpad paths with `<scratchpad>/`.
- Replace real-API message and request ids (`msg_01…`, `req_01…`) with `msg_real_<n>` and `req_real_<n>`. Use one number per distinct id, so ids that matched still match.
- Never commit a run made under a personal Claude config, a seat token, or an email address.
- Run `gitleaks git --pre-commit --staged --redact .` before committing.

## Index

| # | experiment | date | version | result in brief | sure |
|---|---|---|---|---|---|
| 7 | [cross_version_socket_roundtrip](cross_version_socket_roundtrip/) | 18 Nov | (driver) | old client and new service round-trip exactly | reported |
| 31 | [real_tool_loop_through_driver](real_tool_loop_through_driver/) | 25–28 Nov | 2.1.326 | a whole tool loop through the driver on the real API | raw |
| 35 | [duplicate_key_tool_input](duplicate_key_tool_input/) | 28 Nov | (driver) | the driver kept the last of two repeated keys | raw |
| 36 | [contract_test_runs](contract_test_runs/) | 24–25 Nov | 2.1.112, 2.1.325, 2.1.326 | the contract test passes 7 of 7 | raw |
| 46 | startup_on_a_slow_board | 24 Nov | 2.1.112 | a spare cut a 14 s first call to about 1 s | reported |

## The experiments

### 7. cross_version_socket_roundtrip
- **18 Nov. This tests the driver, not Claude Code.**
- **Result:** the client at https://github.com/intersyntactic/claude_code_driver/commit/c8c9ae1, talking to the service at https://github.com/intersyntactic/claude_code_driver/commit/b2f844c with a fake model, round-trips exactly, including CRLF, NUL, non-ASCII and refusals.
- **Evidence:** [`cross_version_socket_roundtrip/`](cross_version_socket_roundtrip/). The code was written against `service.dart`, removed in 0.6.0, so it no longer builds; analysis skips that folder.
- **Reported.**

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

### 46. startup_on_a_slow_board
- **24 Nov, driver 0.7.0, Claude Code 2.1.112 on a VisionFive 2 (riscv64), against a stand-in Messages API that answers at once or after 3 s.**
- **Question:** how much of a call is Claude Code's startup, and how much do spares and live sessions save?
- **Result:**

  | Node | API | first call | with a spare |
  |---|---|---|---|
  | 20 | at once | 14.0 s | 0.9–1.5 s |
  | 20 | 3 s | 16.6 s | 3.8 s |
  | 24 `--no-sparkplug`, warm compile cache | at once | 7.8 s | 1.1 s |
  | 24 `--no-sparkplug`, warm compile cache | 3 s | 10.7 s | 4.1 s |

  - A spare left waiting with nothing else running took 0.5–0.75 s from message to result; one whose replacement was starting beside it shared the board's cores.
  - A live session, API answering after 3 s: a trajectory's first step 16.9 s on Node 20 (11.0 s on Node 24 with a warm compile cache), each step after it 3.1–3.2 s.
- **Since:** the driver no longer runs on riscv64 (0.16.0), so this board's numbers are an upper bound on startup; no native Claude Code has been timed the same way.
- **Driver:** https://github.com/intersyntactic/claude_code_driver/commit/c38b877 and https://github.com/intersyntactic/claude_code_driver/commit/e7ccad2
- **Reported:** the numbers were in the README only.

## Never run

- Whether `INTERSYNTACTIC_MODEL_SEAT_1` is the same account as CAM's seat.
- Whether the `aboutClaudeCode` paragraph changes what the model says about its working folder, shell and OS.
- Real calls and the memory of a kept `claude` on enspyr-syd.

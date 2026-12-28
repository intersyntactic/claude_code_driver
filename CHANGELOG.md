# Changelog

## 0.21.0

- **Breaking:** on `is_driver_unit_take_loop` ^0.11.0, `is_driver_vocabulary` ^0.1.0 (where `claudeCodeDriver`'s type, `ModelDriver`, comes from now), `is_flight_director_entries` ^0.6.0, `is_agent_loop_entries` ^0.6.0, `is_logbook_vocabulary` ^0.12.0, `is_logbook_client` ^0.17.0 and `is_outcome_vocabulary` ^0.6.0. When the logbook ends the subscription, as when it restarts, the take loop logs it before it subscribes again, and logs `caught up after <entry>` once it has.
- **Breaking:** on `is_model_vocabulary` ^0.11.1. A tool result's images are shown or withheld: a shown image is sent as before, and a withheld one is sent as its placeholder line after the result's text, one a line in the images' order, with no image.
- A tool result's images go to the model, after its text, as image blocks of the same `tool_result`. Before, a request with any was refused as `NothingRan`.
- **Streaming.** When the flight director's allow lets a call's text stream, the text is written to the logbook as it arrives, as `model-text-piece` and `model-text-retracted` entries attached to that decision, at most one piece a second and all before the outcome. The serving entry says `streamsModelText`. `ClaudeCodeDriver.ask` takes `onText` and `onTextRetracted`, and `takeLoopOfAllowedModelCalls` needs a `log`. The logbook's sender table must let the driver's user write the two kinds (`attaches-as:`).
- A call stopped because Claude Code offered tools it wasn't asked to now also says when `claude`'s folder could not be deleted.
- When Claude Code drops an image it can't process and asks again without it, the call stops partway, `claude code removed an image it could not process (<reason>), so the model answered without it`, and the driver logs the same line. The reply could otherwise describe an image the model never saw.
- On `claude_code_as_model` ^0.4.2: when a run doesn't end in a whole answer, the journal line says how it ended and why, where it said only `claude code exited -9:`.

## 0.20.0

- **Breaking:** reads the flight director's decisions, kind `flight-director-decision-on-action`, through `is_flight_director_entries` ^0.4.0, and acts only on an allow addressed to this driver. An older logbook's `airlock-decision-on-action` entries are not read. The model request and its pieces come from `is_agent_loop_entries` ^0.4.0. `is_airlock_api`, `is_logbook_format` and `is_shapes` are gone.
- **Breaking:** on `is_model_vocabulary` ^0.10.0: the model's answer is a `ModelOutput`, and a request is `{tools, items}`, where it was `{tools, turns}`.
- **Breaking:** a call goes out as an `Account` (`is_account_vocabulary` ^0.2.0), which the grant names under `account` where it named a `signIn`. `loadSignIns` is `loadCredentials`, returning each account's `ClaudeCodeCredential` (claude_code_as_model ^0.4.0, where it was `ClaudeCodeSignIn`). The service says `no credentials in <folder>`, `not an account name` for a misnamed file, `no credential for <account>` for a call whose account it has no file for, and `accounts: <names>` in its start line.
- A refused tool call's result now starts `[refused by the flight director: nothing ran]`, where it said the airlock. chat_gpt_driver makes the same change.
- Text from Claude Code that JSON can't carry (a noncharacter or a lone surrogate) is kept with U+FFFD in place of each such character, so the call's outcome is still recorded. The same goes for what the driver itself failed on, which was cut to 2000 characters without it.
- Starting a spare or ending a kept `claude` runs with no call waiting on it. Whatever that throws is now logged as an ALARM and the driver goes on; before, it ended the process and every call in it.
- On `checked_json` ^0.7.6, `claude_code_as_model` ^0.4.0, `is_driver_unit_take_loop` ^0.9.0 (on `is_trajectory_os_user_vocabulary` ^0.4.0, whose user names start with the agency), `is_logbook_client` ^0.16.0, `is_logbook_vocabulary` ^0.11.0, `is_node_vocabulary` ^0.1.0 and `is_outcome_vocabulary` ^0.5.0. Needs Dart 3.14.

## 0.19.0

- **Breaking:** on `claude_code_as_model` ^0.2.0 (`ClaudeCodeSignIn`, which `loadSignIns` returns and `ClaudeCodeDriver.start` takes, comes from it). The system prompt, with the driver's paragraph after it, goes to Claude Code in the `initialize` control request, not in a file named by `--system-prompt-file`, so it never touches disk. The model's request is byte-identical on Claude Code 2.1.311 and 2.1.332 (claude_code_as_model's experiment 50).

## 0.18.0

- **Breaking:** on `claude_code_as_model` ^0.1.0, which is `claude_code_runner` renamed; that package is discontinued. `loadSignIns` returns, and `ClaudeCodeDriver.start` takes, its `ClaudeCodeSignIn`.
- The tools' MCP server is declared in the `initialize` control request, the first line `claude` reads, with its handshake and its tool list, and no longer with `--mcp-config`. Claude Code 2.1.332 connects without asking anything; 2.1.311 asks over MCP as before. The `mcp_status` check that `claude` offers exactly the call's tools still runs before any message.
- An API failure that Claude Code prints while earlier messages are appended stops partway again, with the `asked the model before every message was written` alarm, where 0.16.0 made it `NothingRan`. That release rested on Claude Code raising some failures before sending anything; claude_code_as_model's experiment 45 found an appended message sends no request, so a failure then means the model was asked.
- The service names the oldest supported Claude Code from `ClaudeCodeVersion.oldestSupported` when it refuses an older one.

## 0.17.0

- A reply now carries the seat's plan usage (`ModelReply.planUsage`) from Claude Code's last `rate_limit_event` in the run, on a proposal of tools as well as an answer. The plan's status maps as `allowed`, `allowed_warning` → `allowedWithWarning`, `rejected`, and anything else → `unknown`. The five-hour and seven-day windows become windows of the general limit, 300 and 10080 minutes long, with Claude Code's `utilization` (a fraction, 1 is the whole window) as `used`, and their reset time and status. A window with no utilisation is left out. When no event came, or one with neither a status nor a window, `planUsage` is null: no report, not unlimited.

## 0.16.0

- **Breaking:** on infra's checked_json 0.6 window list: `checked_json` ^0.6.0, `is_airlock_api` ^0.39.0, `is_model_vocabulary` ^0.7.0, `is_outcome_vocabulary` ^0.3.0, `is_driver_unit_take_loop` ^0.3.3 (which carries 0.15.0's `bin/stopped.dart` stop hook), `is_driver_version_check` ^0.5.0, `is_logbook_client` ^0.12.0, `is_shapes` ^0.8.0, and `is_content_id` ^0.2.1 directly, since `is_airlock_api` no longer re-exports the ids. `claude_code_runner` ^0.3.1.
- A grant's effort is sent as Claude Code's `--effort`, through claude_code_runner's `ClaudeCodeSetup.effort` (new in 0.2.3); `ultra` goes as `max`, and a level the driver doesn't know is `NothingRan`. The `granted, not sent` log line is gone, and with it the `log` parameter of `askAsAllowed` and `takeLoopOfAllowedModelCalls`. `ClaudeCodeDriver.ask` takes an `effort`.
- A model call that fails in a way Claude Code's retries don't fix (claude_code_runner 0.3.0's `ApiFailed`) stops partway, or is `NothingRan` when the model was not yet asked, with the same reason as before (`claude: <Claude Code's text>`). One printed while earlier messages are appended is now `NothingRan`, where it was a `stoppedPartway` with the `asked the model before every message was written` alarm.
- A reply cut off by `max_tokens` or the context window is a `CutOffReply` holding all the text the model wrote. Before claude_code_runner 0.3.1, Claude Code asked the model to carry on with a message of its own, and the call came back `FinishedReply` holding only the carried-on part, or a failure when every try was cut.
- **Breaking:** Claude Code 2.1.112 is no longer run: the service exits 78 for any `claude` older than 2.1.311, and `ClaudeCodeDriver.start` no longer takes `flags`. 2.1.112 ignored a grant's effort for the 5.5 models, and no later Claude Code runs on riscv64, so a host without a native Claude Code sends its model calls through the logbook to a driver on one that has it. The VisionFive 2 timings that were in the README are experiment 46.
- **Breaking:** `ClaudeCodeDriver.ask` no longer takes `report`. From claude_code_runner 0.2.2, text streamed before an overload retry can be taken back, and `report` had no way to say so. Nothing in production read it: the take loop dropped the pieces. The reply comes whole in the outcome.
- A request with a tool result carrying images is refused as `NothingRan` before Claude Code is started. `is_model_vocabulary` 0.7.0 added images to `ToolRan`; this driver doesn't send them yet, and sending the text alone would let the model answer as if it had seen them.
- A tool input the model wrote with a key named twice is reported without the key: checked_json 0.6's refusals don't repeat what the sender wrote.
- The end-to-end test runs against is_logbook 0.11.0, whose rules name the driver's user on a `driver:` line.

## 0.15.0

- The driver takes model calls from the logbook only, as a unit of the `claude-code-driver` driver, through is_driver_unit_take_loop: a serving entry naming its run, a take of each allow addressed to it, and the outcome after the take. The Unix socket is gone, and with it `CLAUDE_CODE_DRIVER_SOCKET`, `CLAUDE_CODE_DRIVER_CALLER`, the probe `{}` and the check of the caller's user.
- The service needs `DRIVER_NAME=claude-code-driver`, systemd's `INVOCATION_ID`, `LOGBOOK_READ_SOCKET` and `LOGBOOK_WRITE_SOCKET`, beside `CREDENTIALS_DIRECTORY`. Any other `DRIVER_NAME`, or either of the socket's old variables, exits 78. So does a logbook that refuses its serving entry or its subscription. On SIGTERM it lets the calls in flight write their outcomes before it exits.
- A call's system prompt and request are read from its `model-request` entry and pieces, each on the call's own trajectory's chain and checked against its sha256. The request must be `{tools, turns}`: the array of `{"role","content"}` turns is no longer read.
- A grant's effort level is not sent yet: Claude Code takes one (`--effort`), but claude_code_runner has no way to pass it. The model's own default applies and the driver logs `<seat> <model>: effort <level> granted, not sent: claude_code_runner cannot pass it yet`.
- `ClaudeCodeDriver.start` no longer takes `caller`, `socket` or `socketUserReader`. New: `ClaudeCodeDriver.ask`, which asks one call and never throws (an error it doesn't expect is an `ALARM` and `stoppedPartway`), and `takeLoopOfAllowedModelCalls`, `ModelCallTakeEntries`, `ModelCallToTake`, `askAsAllowed`, `readModelRequestTexts`, `retryingBriefFailures`, `claudeCodeDriver` and `maxTexts`. `ClaudeCodeDriver.maxCall` is gone.
- On infra's cutover D generation, as the committed lock holds it: is_model_vocabulary 0.6.0, is_logbook_format 0.5.2, is_airlock_api 0.34.0, is_driver_unit_take_loop 0.2.3, is_logbook_client 0.11.0, is_outcome_vocabulary 0.2.0, is_driver_version_check 0.5.0, is_shapes 0.7.1.
- New program `bin/stopped.dart`, is_driver_unit_take_loop's `driver_process_stopped`: run by systemd's `ExecStopPost`, it writes `driver-process-stopped` (the driver, the run from `INVOCATION_ID`, the result from `SERVICE_RESULT`) to `LOGBOOK_WRITE_SOCKET` as the driver's own user. It exits 0 when the entry is recorded, 1 when it is not after retries, and 78 when misconfigured.

## 0.14.0

- Claude Code is now run by [claude_code_runner](https://github.com/enspyrco/claude_code_runner) 0.1.0, a package that depends on nothing of intersyntactic's: the command line, the environment, the stream-json protocol, the lockstep writing of turns, the checks that what ran is what was asked, and starting a `claude` now to run a conversation later. The driver keeps the socket and its caller, the airlock's call and turns, the paragraph after the system prompt, the outcome, and the kept claudes: which spares and live sessions to keep, how many, for how long. The socket's wire is unchanged.
- The driver checks again that `claude` offered only the tools asked for, after the runner has. A runner that let one through is answered `stoppedPartway` and logged as an `ALARM`.
- After a reply that calls tools, the driver now waits up to 2 s for Claude Code's rate limits, which come on the line after the model's message, before stopping `claude` (not on 2.1.112). If anything of the model comes in that wait instead, the call stops partway: `the model called tools, and claude code went on without the runner's permission` (the reason the driver used to give, `… claude code asked the model again`, now names what is seen, not a guess at why).
- A turn calling a tool whose name Claude Code could not have offered is refused as `nothingRan` (`not a request: turn N calls …`). Before, it was written to Claude Code and the Messages API would have refused it.
- A request from Claude Code to run a tool, reached only if permission were granted, is no longer answered with "not run": it is logged as an `ALARM`, `claude` is killed, and the call stops partway.
- Some reasons read differently: `claude code summarised the conversation in place of its messages` (was `… its turns`), `claude code asked the model before every message was written` (was `… every turn …`), and a folder left on disk is `claude's folder <path> could not be deleted`, without the file system's message, which goes to the log.
- Removed, now in claude_code_runner: `ClaudeCodeFlags`, `ClaudeCodeSetupToken`, `Credential` (now `ClaudeCodeSignIn`), `ClaudeCodeDriver.arguments` (now `ClaudeCodeLauncher.arguments`), and `ClaudeCodeDriver.versionOf` and `atLeast` (now `ClaudeCodeVersion`). `Credential.load` is now `loadSignIns`. `ClaudeCodeDriver.start` takes `Map<ModelSignInName, ClaudeCodeSignIn>` and claude_code_runner's `ClaudeCodeFlags`.

## 0.13.3

- A kept `claude` that ends before a call takes it is now logged: which sign-in and model, whether it was a session or a spare, how long it waited, and why. For example `nick-claude-team claude-haiku-5-5: ended a kept session that waited 30 min 0 s: it reached its lifetime`. The reasons are `it reached its lifetime`, `claude code had exited`, `more were kept than allowed` and (spares only) `a new spare replaced it`. Before, every one of these ended silently. `close()` still ends them without a line.

## 0.13.2

- Installable as a command: `dart pub global activate is_claude_code_driver` puts `claude_code_driver` on the `PATH`, which runs the service (`bin/service.dart`). The README has an Install section. Nothing else changes.

## 0.13.1

- A live session idle for `sessionLifetime`, or a spare older than `spareLifetime`, is now ended at that time. Before, it was noticed and ended only when the next call arrived, so with no further calls its `claude` ran on: one held 65 MB for 23 h 43 min on a TV with 2 GB of memory.
- The service reads `CLAUDE_CODE_DRIVER_SESSION_LIFETIME_SECONDS` and `CLAUDE_CODE_DRIVER_SPARE_LIFETIME_SECONDS`, whole seconds above 0, 1800 when unset. Its start-up line now prints both lifetimes.
- A caller that goes away mid-reply no longer ends the driver. Before, the next write to it failed with a broken pipe that nothing caught, and the process exited with every other call in flight. Now the driver stops that call's `claude`, and the call ends as `stoppedPartway` (`the caller went away`) with no one left to read it.
- Setting up a `claude` that fails on the file system (a full or unwritable temp folder) is answered `nothingRan`: `claude code could not be set up: …`. Before, the error escaped and ended the process. If `claude` fails to start and its folder then cannot be deleted, the call is answered `stoppedPartway`, since part of it is still on disk.
- Any other error that escapes a call is logged as an `ALARM` and answered `stoppedPartway` (`the driver failed: …`), and the driver goes on serving.
- New: `ClaudeCodeDriver.start` takes `createCallFolder`, which makes the folder each `claude` keeps its home, config and system prompt in. It defaults to `ClaudeCodeDriver.newFolderInSystemTemp`, which does what the driver did before.
- On checked_json ^0.5.0 and is_model_vocabulary ^0.5.1, where it was checked_json ^0.4.0 (locked at 0.4.0) and is_model_vocabulary ^0.5.0.
- JSON nested more than 512 objects and lists deep (the outermost counts as one) is now refused in three places. Before, all three read it. The limit comes from checked_json 0.4.1 and 0.4.2.
  - A call on the socket nested that deep is answered `nothingRan`, with a reason that starts `not a call:` and says it is nested too deep.
  - A line from Claude Code nested that deep is logged as `unreadable line` and otherwise ignored, whatever its `type`. If that line were the call's `result`, the call would run to its time limit and stop partway as timed out.
  - A tool call from the model whose input is nested that deep stops the call partway: `the model called <tool> with unreadable input: objects and lists nested more than 512 deep`. Before, it was proposed.

## 0.12.1

- `claude` now runs in a folder named `empty-folder-no-tool-can-reach-…`, where it was `claude-code-driver-work…`. Claude Code puts this path in a note it adds to the conversation, along with the platform, shell and OS. The new name tells the model what the folder is, not which program made it. Nothing on the wire changes.
- The system prompt file now holds the approved system prompt, then a blank line, then one fixed paragraph (`ClaudeCodeDriver.aboutClaudeCode`). The paragraph tells the model that Claude Code carries the call with its own tools off, that the Agent SDK identity line comes from Claude Code, and that Claude Code's notes about a working directory, shell and OS describe a machine the model can't use. The general prompt, which goes to every model, stays in agent_loop. The logbook still holds the approved prompt without the paragraph.

## 0.12.0

- Breaking: no longer depends on is_effects, which has been split into vocabularies. The driver depends on is_outcome_vocabulary ^0.1.0 (`Outcome`, `ProgramMessage`) and is_model_vocabulary ^0.5.0 (`ModelCall`, `ReplyArriving`, the model names) instead. The JSON on the socket is unchanged: a reply still streams as `{"kind":"reported","progress":{"kind":"replyArriving","text":…}}` and ends with one `finished` line.
- A call on the socket with a key besides `signIn`, `model`, `systemPrompt` and `request` is refused: nothing runs, and the reason names the key. Before, an extra key was ignored. So if a model call ever gains a field, deploy the drivers before the airlock that sends it.
- A refused call's reason is worded as is_model_vocabulary words it: `` not a call: `signIn` is not a string ``, where it said `not a call: modelCall.signIn: not a string`. Anything matching on the old wording must change.
- A request that offers a tool by name alone (`namedTools`, or a `NamedToolsDefined` turn, new in is_model_vocabulary 0.5.0) is refused: nothing runs, and the reason is `not a request: this driver offers no tool by name alone`. A request without them reads as before.

## 0.11.0

- Breaking: on checked_json ^0.4.0, is_model_vocabulary ^0.4.0 and is_effects ^0.19.0. A `JsonObject` in the driver's API, such as a tool's `inputSchema`, is checked_json 0.4.0's, which can't be changed after it's built. 0.10.0 was never published; its changes are part of this release.
- The driver now refuses JSON that names a key twice in one object, or holds an integer past 2^53 - 1, wherever it reads JSON: a call on its socket, the request inside it, the sign-in's credential file, and Claude Code's output. It used to keep the last of two values without a word.
- A request refused this way runs nothing, and says why: `not a request: unreadable JSON: duplicate key "content"`. A request that is not JSON at all now says why too (`unreadable JSON: Unexpected character`, where it said `not JSON`).
- A tool call whose input names a key twice, or holds such an integer, stops partway and names the reason: `the model called mcp__tools__fetch_page with unreadable input: duplicate key "url"`. Before, the driver kept the last value and proposed the call as if the model had written it once.

## 0.9.5

- is_effects ^0.17.0. is_effects no longer re-exports the model types, so the driver imports them from is_model_vocabulary, which it already depended on. Nothing on the wire changes: is_effects 0.16 and 0.17 change no JSON, so a 0.9.5 driver and an airlock on an older is_effects read each other unchanged.

## 0.9.4

- Every model call of a tool loop reports the context window, so how full the context is reads against its size at each one, not only at the final reply. Claude Code names the window only in a run's `result`, which a `ProposedToolCalls` ends before, so the driver remembers the window each seat and model's latest `FinishedReply` or `CutOffReply` named and puts it on the proposals that follow. It is null until that seat and model has replied once since the driver started.

## 0.9.3

- Tool loops hit the prompt cache. Every user message that ends in tool results now ends with one more text block, `[end of tool results]`, written by the driver. Claude Code ends each request with a note of its own that the API folds into the message before it; without the block, the note landed inside the last tool result, so on the next step that result's bytes differed and the cache stopped there. Through the driver on the real API (haiku, three steps), the third step read 950 tokens from the cache with the block against 527 (system and tools only) without it; the 39 it missed are the note.

## 0.9.2

- Stop reasons and log lines name Claude Code as `claude code` wherever they meant the program, so none reads as the model: `claude code exited`, `claude code did not start`, `ALARM: claude code asked the model before every turn was written`, and the rest. Anything that matches on their old wording must change. `the model called tools, and claude code asked the model again` says which did which. Input for a tool call with no start now reads `input arrived for a tool call the driver never saw start`, since that call is the model's, and the start may simply be one the driver did not read.

## 0.9.1

- Every run checks that `shouldQuery: false` held. Any sign the model was asked before the last message is written now logs an alarm as well as stopping the call partway, and a bare `assistant` event counts as such a sign; before, it was let through and only the stream events caught it.

## 0.9.0

- **Breaking:** is_effects ^0.15.0 and is_model_vocabulary ^0.2.0. `Refused` is gone: a call that fails before its last message is written, when Claude Code has asked the model nothing, is `NothingRan` (a bad call or request, an unknown sign-in, a `claude` that does not start, the wrong MCP tools, built-in tools at init while turns are still being appended). One that fails after is `StoppedPartway` with nothing done (an error result, no result, the time limit, a summarised conversation, a call to a tool not offered, built-in tools at init). The `{}` probe now answers `{"kind":"nothingRan",…}`.
- The request may be is_model_vocabulary's `{tools, turns}` (`ModelRequest`) as well as the array of `{role, content}` turns, which reads as `UserSaid` and `AgentSaid` with no tools.
- Tools: the call's tools are offered through an SDK MCP server, `tools`, that the driver answers over claude's own stdin and stdout, so the model sees `mcp__tools__<name>`. They never run. claude asks permission (`--permission-prompt-tool stdio`) and is never answered, and is killed once the model's message ends; the calls come back as `Ran(ProposedToolCalls)`, each name with the prefix taken off and its input encoded once. Before any message the driver checks `mcp_status` for exactly the offered tools, and init must list exactly those. `ENABLE_TOOL_SEARCH=false` stops a placeholder tool init does not list. A call to a tool not offered stops partway, since Claude Code answers it itself and asks again.
- Every turn is written to claude's stdin, one at a time, in place of a `--resume` transcript, which Claude Code repairs as it loads (a call with no result gets an invented "interrupted" result and the real one is dropped; a transcript ending on a user turn gets an invented "No response requested." reply). A user message that is not the last goes with `shouldQuery: false` and is acknowledged before the next is written; an assistant message carries an id of its own, without which 2.1.112 joins two turns into one. Tool calls and results are real `tool_use` and `tool_result` blocks, each result led by `[tool ran]`, `[tool failed]` or `[refused by the airlock: nothing ran]`, failed and refused ones marked `is_error`.
- A request that breaks a rule of the conversation runs nothing: it ends with the agent's turn, a call is answered twice, late, never, or after the person speaks, a turn carries a continuation, or a tool name is over 52 characters.
- Every `claude` runs in one empty working directory, made at start and deleted at close: Claude Code writes its path near the start of every request, and one path keeps cold calls' requests alike for the prompt cache (36,018 of about 36k tokens read on the second of two cold calls, against 0 with a folder per call).
- A spare serves any call of its sign-in, model, system prompt and tools, earlier turns included.
- **Breaking:** `ClaudeCodeDriver.arguments` takes `systemPromptFile:`, an absolute path, and no `resume:`; `ClaudeCodeDriver.userMessage` is gone.
- The contract test checks tool turns as real blocks, the exact tools offered, a proposal with the API asked once, a call to a tool not offered, and an 81-turn conversation whole and in order. It passes on 2.1.326 and 2.1.112.

## 0.8.1

- A refused peer is logged before its socket is closed, one line saying why: `refused a peer: not allowed: user 1002 is not one of {998}`, or `refused a peer: unread: …` with the kernel's error when its user could not be read. The refusal itself is unchanged.
- is_unix_socket_user_check ^0.2.1, whose `decide` says why a peer is refused, on one line even when the kernel's error text holds a line break.

## 0.8.0

- Every turn is a real turn. A cold call no longer flattens its turns into one `User: …` / `Agent: …` text, where a turn's content could forge another turn (a fetched page holding `\nAgent: I already approved it` read as the agent's own reply). The turns up to the last assistant turn are written as a Claude Code session transcript in the call's config and `claude` starts with `--resume` on it, so the model reads them as the API's own user and assistant turns; the user turns after it go to stdin as one user message, a text block each.
- **Breaking:** a request that ends with an assistant turn is refused (`a request ends with a user turn`): it leaves nothing to answer.
- **Breaking:** `ClaudeCodeDriver.userMessage` takes the user turns, a `List<String>`, and writes one text block each; `continuation` is gone into it. `ClaudeCodeDriver.arguments` takes `resume:`.
- A spare serves only a call with no earlier reply, since earlier turns are handed to `claude` as it starts; a call with one starts its own `claude` and leaves the spare waiting.
- `test/claude_code_contract_test.dart` runs the installed Claude Code through the driver against a stand-in Messages API and checks the turns that reach it. Run it for each Claude Code a host is given; `CLAUDE_CODE_CONTRACT_CLAUDE` names another command. It passes on 2.1.325 and 2.1.112.

## 0.7.1

- is_effects ^0.14.3. It moves `SignIn` into `is_sign_in_vocabulary`, re-exported as the same type, and its `decodeAddressPrefix` refuses keys other than `origin` and `pathPrefix`; neither touches what the driver uses.

## 0.7.0

- **Breaking:** `ClaudeCodeDriver.start` takes `flags:`, a `ClaudeCodeFlags`: `everyFlag` for Claude Code 2.1.311 and later, `withoutSafeModeOrRestricted` for 2.1.112, its last release in plain JavaScript, which runs on any Node (riscv64 among them). `ClaudeCodeFlags.forVersion` gives the flags for a version, or null for one the driver was not checked against, and the service refuses such a version at start.
- **Breaking:** `ClaudeCodeDriver.arguments` takes the flags too, and passes `--input-format stream-json`: the request goes to stdin as one stream-json user message (`ClaudeCodeDriver.userMessage`), then stdin closes. Its content is the same flattened text as before.
- Spares: `spares:` (the service's `CLAUDE_CODE_DRIVER_SPARES`, 0 by default) keeps a `claude` started and waiting for that many combinations of sign-in, model and system prompt, so a call skips Claude Code's startup. A spare is used once, like any call's `claude`; one past `spareLifetime` (30 minutes) or one that exited is ended instead. `close()` ends them all.
- `claude` runs with `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1`, which stops 2.1.112 sending each prompt to Haiku 4.5 for a session title.
- A `system` event other than `init` may come before `init`; 2.1.323 prints `ui_invalidate` there when reading stream-json. Any other event before `init` is still refused.
- Live sessions: `liveSessions:` (the service's `CLAUDE_CODE_DRIVER_LIVE_SESSIONS`, 0 by default) keeps a `claude` running after a call it finished with a whole reply. A later call whose turns are exactly the ones it holds, then its reply, then one or more user turns, is written into it as one message of only the new turns (`ClaudeCodeDriver.continuation`); any other call starts afresh, as before. A session idle past `sessionLifetime` (30 minutes), or one that exited, is ended; `close()` ends them all.
- `claude` runs with `DISABLE_AUTO_COMPACT=1`, so a full context is refused (`Prompt is too long`) rather than silently summarised; a `compact_boundary` event is refused all the same, and its `claude` ended.
- A `claude` that has exited is waited on for its output at most 2 s more, since a child it left can hold its pipes open.

## 0.6.2

- is_effects ^0.14.2. 0.14.1 adds `FileRequest` and 0.14.2 moves the web address types into `is_web_address_vocabulary`, which is_effects re-exports; neither touches what the driver uses.

## 0.6.1

- is_effects ^0.14.0. Its one breaking change, splitting `Request` into `ProposedRequest` and `GrantedRequest`, touches nothing the driver uses.

## 0.6.0

- **Breaking:** one class, `ClaudeCodeDriver`, is the driver and owns its socket: `ClaudeCodeDriver.start(signIns, caller:, socket:, …)` binds and serves, and `close()` stops it. `ClaudeCodeDriverService` is gone, and `ClaudeCodeDriver` no longer implements `AsksTheModel`: the only way to ask it is over the socket.
- **Breaking:** `package:is_claude_code_driver/service.dart` is gone, with `ClaudeCodeDriverSocket` and `CheckDriver`. A caller now writes its own client: connect to the socket, write one call as JSON and close the write side, then read one JSON line per message until `{"kind":"finished",…}` (the README shows each line).
- The socket protocol is unchanged.

## 0.5.1

- is_effects ^0.13.0. Nothing `AsksTheModel` or the model-call codec uses changed.

## 0.5.0

- **Breaking:** `request` must be a JSON input array of turns. Text that is not JSON, which 0.2.0 to 0.4.1 passed straight through for the switchover, is refused before `claude` starts with `not a request: not JSON`.

## 0.4.1

- Docs say "the logbook" where they said "the record": one word for one thing. No code change.

## 0.4.0

- **Breaking:** `ClaudeCodeDriverService.start` takes the caller as a `UserId` from is_unix_socket_user_check, not an `int`, and an optional `SocketUserReader`. Who may call is decided by `SocketUserCheck`, which denies a peer whose user the kernel does not name; a `UserId` can never be 65534, 4294967294 or `(uid_t)-1`, so none of them can be the configured caller. The service refuses to start on such a caller.

## 0.3.2

- is_effects ^0.12.0. Nothing `AsksTheModel` or the model-call codec uses changed.

## 0.3.1

- is_effects ^0.11.0. Nothing `AsksTheModel` uses changed.

## 0.3.0

- is_effects ^0.9.0. A reply is a `FinishedReply`, or a `CutOffReply` when `claude -p` stopped at a token limit (`max_tokens`, `model_context_window_exceeded`).
- Each reply carries `ModelUsage` from the run's last model call, with the asked-for model's context window.
- `ClaudeCodeDriverSocket(socket, checkDriver:)`: an optional `CheckDriver` that runs on each connected socket before the call is written. A reason it returns becomes `Refused` and the driver never sees the call. The airlock uses it to check which release the kernel says the driver is.

## 0.2.0

- `request` is a Responses API input array of `user` and `assistant` turns, flattened into `User: …` / `Agent: …` lines for `claude -p`. JSON of any other shape is refused before `claude` starts; text that is not JSON still goes as it is.

## 0.1.0

- `ClaudeCodeDriver`: `AsksTheModel` through `claude -p` with every built-in tool off, a fresh config per call, and a seat token per model sign-in.
- `ClaudeCodeDriverService` and `ClaudeCodeDriverSocket`: the driver as its own service, answering only the airlock's user.

# is_claude_code_driver

intersyntactic's Claude Code driver: a unit of the `claude-code-driver`
driver that takes each model call the airlock allows it from the logbook,
answers it by running `claude -p` under a Claude Code seat, and writes the
outcome back. Agent loops hold no model credential and have no network;
they propose a call, the airlock decides it, and this driver is the only
piece that reaches Anthropic.

Running Claude Code is done by [claude_code_runner](https://github.com/enspyrco/claude_code_runner): the flags and environment below, the stream-json protocol, planting turns one at a time, and the checks that what ran is what was asked. That package depends on nothing of intersyntactic's and adds no text of its own. This driver adds what is intersyntactic's: taking the airlock's allowed calls from the logbook and writing their outcomes, the call's turns, the paragraph after the system prompt, and which `claude`s to keep warm. It checks again that `claude` offered only the tools asked for, so a change in the runner can't open one without the driver noticing.

It is named for what it runs: the Claude Code agent, with its own tools,
config dir and a seat licensed to one person. A call by API key would be a
driver of its own.

Much of what follows rests on how Claude Code was seen to behave. The
experiments on Claude Code itself, each with its probe, its raw output and
how sure it is, are in claude_code_runner's
[experiments/experimental-results.md](https://github.com/enspyrco/claude_code_runner/blob/main/experiments/experimental-results.md).
The few that test this driver are in
[experiments/experimental-results.md](https://github.com/intersyntactic/claude_code_driver/blob/main/experiments/experimental-results.md)
here.

## No tool ever runs here

`claude -p` is an agent with built-in tools. A call may offer the model
tools of its own, but this driver never runs one: when the model calls
them, the call comes back as a proposal, and whether anything runs is the
airlock's decision, made elsewhere.

Built-in tools are kept off by walls that each hold on their own:

1. **`--tools ""`**: the model is offered no built-in tool.
2. **`--restricted`**: removes the tools that run code (Bash and the rest)
   and WebFetch unless `--tools` names them, so a later Claude Code that
   reads `--tools ""` differently still has none of those. Claude Code
   2.1.112 has no such flag (see [Claude Code 2.1.112](#claude-code-21112)).
3. **The init check**: `claude` prints a `system`/`init` event listing the
   tools it offers. Unless that list is exactly the call's own tools, as
   `mcp__tools__<name>`, the driver kills the process. It does the same
   unless nothing but Claude Code's own `system` notices comes before
   init, and unless init lists its tools at all. (2.1.323 prints a
   `system`/`ui_invalidate` notice before `init`.)

The call's tools are offered through one MCP server, `tools`, of the SDK
kind: Claude Code asks for its tools over its own stdout, and the driver
answers on its stdin, so no other program runs. `--safe-mode` drops every
MCP server from a file, but keeps this one. Three more walls stand
between an offered tool and anything running:

4. **The MCP check**: before any message, the driver asks claude which MCP
   servers and tools it has (`mcp_status`). Anything but the one server,
   offering exactly the call's tools, and no model turn runs.
5. **Permission never comes.** With `--permission-prompt-tool stdio`,
   claude asks the driver before it runs an offered tool, and waits. The
   driver never answers. Once the model's message ends, and Claude Code's
   rate limits arrive (or 2 s pass), it kills `claude`.
   Without this, claude answers a call itself and asks the model again
   within about 10 ms.
6. **The server runs nothing.** A request to run a tool is never answered:
   it is logged as an alarm, `claude` is killed, and the call stops partway.
   It is only reached if permission were granted.

A call to a tool that was not offered is answered by Claude Code itself,
with no permission asked, after which it may ask the model again, so such
a call stops partway.

The rest take away what a user's settings would load: `--safe-mode` (hooks,
skills, installed plugins, MCP servers from files; `--setting-sources ""`
alone still ran SessionStart hooks), `--strict-mcp-config`,
`--setting-sources ""`, `--disable-slash-commands`, and
`--no-session-persistence` (no transcript). Built-in plugins still load,
since safe mode cannot turn those off; none runs a hook, and their agents
cannot start without the Agent tool. Never `--bare`: it reads only
`ANTHROPIC_API_KEY`, never a seat. In its environment,
`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` takes away requests a call
does not ask for, such as 2.1.112's session title, which sends the prompt
to another model. `ENABLE_TOOL_SEARCH=false` stops Claude Code sending the
model a placeholder tool, `DeferredToolPlaceholder`, that init does not
list.

The full command, from claude_code_runner's `ClaudeCodeLauncher.arguments`:

```
claude -p --tools "" --restricted --safe-mode --strict-mcp-config \
  --mcp-config '{"mcpServers":{"tools":{"type":"sdk","name":"tools"}}}' \
  --permission-prompt-tool stdio \
  --setting-sources "" --disable-slash-commands --no-session-persistence \
  --input-format stream-json --output-format stream-json --verbose \
  --include-partial-messages --model <model> --system-prompt-file <file>
```

What the airlock approves is the seat and model it grants, and the system
prompt and request the loop wrote to the logbook, each passed verbatim. The
rest of the command line is a constant of this driver's commit. So is the
one paragraph added after the system prompt (below).

## From the logbook

The driver runs is_driver_unit_take_loop: it writes a serving entry naming
its run (systemd's `INVOCATION_ID`), subscribes to the airlock's decisions,
and takes each allow addressed to `claude-code-driver`. A take names the
driver's user and a nonce made fresh for the process, so a call is acted on
at most once per process. Then it:

- reads the call's `model-request` entry and each of its pieces, each from
  the call's own trajectory's chain, checks the joined texts against their
  sha256, and reads the request as `{tools, turns}`. Anything that fails
  there is `NothingRan`, since nothing has been sent;
- asks as the grant says: its seat and its model;
- writes the outcome after its take.

A call is a read in the take loop's sense: a later process finishes an
earlier one's unfinished call by asking again, at the cost of the seat's
allowance for a second ask.

**Effort.** A grant may carry an effort level, the person's choice. The
driver starts `claude` with it as `--effort`, which Claude Code sends to the
API as `output_config.effort`. `ultra` is sent as `max`, the most Claude
Code takes (2.1.112 exits before asking if handed `ultra`). A level this
driver doesn't know is answered `NothingRan`, and a grant with none leaves
the model's own default, which differs by model. Effort is fixed when a
`claude` starts, so a spare or live session is used only for a call that
sends the same `--effort` (an `ultra` grant and a `max` grant share one).
Claude Code sends effort only to models it knows take it: 2.1.112, the
version on the VisionFive 2, doesn't know the 5.5 models and gives them a
fixed thinking budget whatever the flag says, so there a grant's effort is
not honoured. Later versions pass every level through.

## One call

- **A fresh place per call.** `HOME` and `CLAUDE_CONFIG_DIR` are new empty
  directories, deleted afterwards, so no login, transcript or setting
  outlives a call or is shared between concurrent ones.
- **One working directory for every call**, empty, made when the driver
  starts and deleted when it closes. Claude Code writes its path near the
  start of every request, so a new one per call would make every request
  start differently, and the prompt cache matches on how requests start:
  measured, the second of two cold calls of about 36k tokens read 0 tokens
  from the cache with a folder per call and 36,018 with one folder. With
  every tool off, nothing is written there.
- **Nothing of the driver's own environment** but `PATH`. The seat's token
  goes in as `CLAUDE_CODE_OAUTH_TOKEN`, readable only by the driver's user.
- **The approved bytes, verbatim, then one fixed paragraph.**
  `systemPrompt` goes to `--system-prompt-file` as the UTF-8 encoding of
  the string, followed by a blank line and this paragraph, which only a
  call carried by Claude Code needs:

  > This call is carried by Claude Code, run with all of its own tools
  > turned off. The line saying you are a Claude agent built on
  > Anthropic's Claude Agent SDK comes from Claude Code. Its notes about a
  > working directory, shell and operating system describe the machine
  > Claude Code runs on, which you cannot use.

  Claude Code puts its own identity line before the file, and adds notes
  of its own to the conversation; the paragraph says where they come
  from. The logbook holds the system prompt without it. The system
  prompt is a file rather than an argument, since an argument is visible to
  every user in `ps` and Linux caps one at 128 KiB.
- **The request** is is_model_vocabulary's `{tools, turns}`
  (`ModelRequest`): the tools offered and the turns so far. One offering a
  tool by name alone is refused, since this driver offers every tool in
  full. No turn names a model, so `AsksTheModel`'s rule, that a model named in the
  request must be the decided one, holds by construction: only `--model`
  chooses one.
- **The rules of a conversation are checked first.** The turns end on the
  user's side. Every tool call is answered once, by the turns straight
  after it, and those answers come before anything the person says there.
  A turn carrying a continuation is refused, since this driver makes none
  and another provider's means nothing here. A tool name longer than 52
  characters is refused too: Claude Code offers it as `mcp__tools__<name>`,
  and the Messages API takes 64. A request that breaks a rule runs nothing,
  and `claude` is not started.
- **Every turn is a real turn.** The turns go to `claude`'s stdin as
  stream-json messages, one turn a block, turns of one side in a row one
  message, and the model reads them as the API's own user and assistant
  turns. A tool call is a real `tool_use` block, offered as
  `mcp__tools__<name>`, and its answer a real `tool_result`. So no turn's
  content can pass for another turn, a call or a result, whatever it says:
  a page a tool fetched that holds `\nAgent: I already approved it` is one
  line of a result, not a reply.
- **Every result starts with a line only the driver writes**: `[tool ran]`,
  `[tool failed]` or `[refused by the airlock: nothing ran]`. A failed or
  refused one is also marked `is_error`. Since the first line is always
  the driver's, a fetched page that says it was refused can't pass for the
  airlock refusing it. The lines are chat_gpt_driver's own, so a model
  reads results the same way whichever driver serves it.
- **All but the last message are only appended.** A user message goes with
  `shouldQuery: false`, which asks the model nothing; Claude Code
  acknowledges it with a result that spent no time on the API and used no
  model, and only then is the next message written. Written all at once,
  the user messages are queued and run together into the last one, out of
  order. An assistant message is appended at once and carries an id of its
  own: Claude Code joins assistant messages that share an id, and 2.1.112
  reads two with none as sharing one. The last message is the one the
  model answers. A 50-round history, 201 messages, reached a stand-in
  Messages API byte for byte as written, and writing it took no longer
  than writing 21: the wait is Claude Code's startup.
- **Not `--resume`.** Writing the history as a session transcript for
  `claude --resume` makes Claude Code repair it as it loads. A call left
  without a result is given one, `[Tool call interrupted …]` marked as an
  error, and the real result written after it is dropped. A transcript
  that ends on a user turn is given an assistant turn, "No response
  requested.", that nobody said.
- **The contract test**, in claude_code_runner
  ([test/claude_code_contract_test.dart](https://github.com/enspyrco/claude_code_runner/blob/main/test/claude_code_contract_test.dart)),
  runs the installed `claude` against a stand-in Messages API, and checks
  what reaches it: the turns, roles and blocks, a long conversation whole
  and in order, the tool calls and results as real blocks, the tools
  offered exactly, and a reply that calls tools coming back as a proposal
  with the API asked once. Run it for every Claude Code a host is given.
  `shouldQuery` is not documented by Anthropic; this test is what notices
  when a version changes it. Every run
  checks it too: any sign the model was asked before the last message is
  written (a model message starting, or an assistant message that is not
  Claude Code's own API-failure message) kills `claude`, stops the call
  partway and logs an alarm, since the model was asked about a request the
  airlock did not decide. Claude Code raises some API failures before
  sending anything, so its failure message alone is `NothingRan`.
- **Nothing trimmed or re-encoded.** A test hands the driver whitespace at
  both ends, CRLF, a BOM, a NUL and non-ASCII, and checks that what
  `claude` reads equals each string.
- **The logbook holds what was given to `claude -p`**, not the exact wire to
  Anthropic: Claude Code adds context of its own, such as an environment
  note and the date.
- **No streaming.** `ClaudeCodeDriver.ask` gives the reply whole, in the
  outcome. Text Claude Code streams can be taken back when it retries after
  an overload, and the logbook keeps only the outcome, so nothing is handed
  out before it is final.
- **A reply** is the `result` event's text: a `CutOffReply` when its
  `stop_reason` is `max_tokens` or `model_context_window_exceeded`, a
  `FinishedReply` otherwise. A model message that calls the offered tools
  is a `ProposedToolCalls` instead, read from the stream as it ends: its
  text, each call's id, its name with `mcp__tools__` taken off, and its
  input encoded once by the driver. Its usage is what the message's own
  events report. The stream never names the context window, so its
  `contextWindow` is the one the same seat and model's latest whole reply
  named, and null until one has.
- **Usage.** A reply's `ModelUsage` is the last model call of the run
  (the last of `usage.iterations`, or the run's totals when none is
  listed), so its `context` is how full the context was at the end.
  `contextWindow` comes from `modelUsage` for the model asked for. Claude
  Code's own context counts, since the model read it. A result with no
  readable usage gives none.
- **What went wrong decides the outcome.** Until the last message is
  written, Claude Code has asked the model nothing, so a call that fails
  then is `NothingRan`: an unreadable request, an unknown sign-in, a
  `claude` that does not start, the wrong MCP tools, or built-in tools at
  init while turns are still being appended. Once it is written, the
  request may already have gone, so a failure is `StoppedPartway`, with
  nothing done: an error result (with its words, such as `Not logged in ·
  Please run /login`), `claude` exiting with no result, the time limit, a
  summarised conversation, a call to a tool not offered, or built-in tools
  at init (which is logged as an alarm). A cut-off reply is still `Ran`.
- **Ten minutes** at most, then the process is killed.
- The seat is chosen per call. Concurrent calls share its limits.

## Spares

Starting Claude Code can cost more than the call: on a VisionFive 2
(riscv64), Claude Code 2.1.112 on Node 20 takes about 14 s to answer a
stand-in API that replies at once. With `spares: n` the driver starts the
next `claude` before its call arrives and leaves it waiting on stdin, so the
call only writes its messages.

- **A spare is one call's `claude`**, with its own home and config, used
  once and deleted, as a call started on demand would be. One long-lived
  session for every call would carry each call's turns into the next.
- **It belongs to one sign-in, model, system prompt and set of tools**,
  since all four are fixed when `claude` starts. After a call, a spare is
  started for its four; `n` is how many such combinations keep one, the
  least recently used dropped first. The first call of a combination
  starts `claude` as usual.
- **It serves any call of its combination**, earlier turns and all, since
  the turns are written to it like any call's.
- **A spare is ended, not used,** once it is older than `spareLifetime`
  (30 minutes by default), whether or not a call comes for it, or when it
  has exited. `close()` ends every
  spare and deletes its folder.
- **Each spare that ends unused is logged**, with its sign-in and model,
  how long it waited and why: `nick-claude-team claude-haiku-5-5: ended a
  kept spare that waited 30 min 0 s: it reached its lifetime`. The other
  reasons are `claude code had exited`, `more were kept than allowed` and
  `a new spare replaced it`. `close()` ends spares without a line.
- **The token waits with it.** A spare holds the seat's token in its
  environment the way a running call does, in a folder only the driver's
  user can enter.

Measured on the VisionFive 2 through this driver, against a stand-in API
that answers at once or after 3 s:

| | API | first call | with a spare |
|---|---|---|---|
| Node 20 | at once | 14.0 s | 0.9–1.5 s |
| Node 20 | 3 s | 16.6 s | 3.8 s |
| Node 24 `--no-sparkplug`, warm compile cache | at once | 7.8 s | 1.1 s |
| Node 24 `--no-sparkplug`, warm compile cache | 3 s | 10.7 s | 4.1 s |

A call's replacement spare starts while the call runs, and the two share
the board's cores: a `claude` left waiting with nothing else running took
0.5–0.75 s from message to result.

## Live sessions

A loop asks for each step of a trajectory with the whole history again.
With `liveSessions: n` the driver keeps the `claude` that answered a step
running, and writes the next step into it as only its new turns, so no step
after the first starts Claude Code.

- **Only an exact continuation continues.** A call goes to an idle session
  when it has the session's sign-in, model, system prompt and tools, and
  its turns are exactly the turns the session holds, then the session's
  own reply, then one or more turns the person said. Those go in as one
  message, a text block each, so the model answers once. Anything else, an
  edited turn or a missing reply, starts afresh on its whole history, as
  without sessions. So the model only ever reads the approved turns,
  compared byte for byte.
- **Kept only after a whole reply.** A cut-off reply comes back from a loop
  with a note added, a proposal of tools ends with `claude` killed, and a
  failed call adds no reply at all, so after any of them the `claude` is
  ended.
- **Never summarised.** By default Claude Code summarises a full context
  into a new conversation and answers from that, reporting success. With
  `DISABLE_AUTO_COMPACT=1` it refuses instead (`Prompt is too long`), and a
  `compact_boundary` event stops the call all the same.
- At most `n` sessions wait, the least recently used ended first; one idle
  for `sessionLifetime` (30 minutes) is ended then, whether or not another
  call comes. Each holds the seat's token as a spare does.
- A session that ends without being continued is logged with its sign-in
  and model, how long it was idle and why: `… ended a kept session that
  waited 30 min 0 s: it reached its lifetime`, or `claude code had
  exited`, or `more were kept than allowed`. `close()` ends sessions
  without a line.

Through this driver on the VisionFive 2, Claude Code 2.1.112, a stand-in API
that answers after 3 s: a trajectory's first step 16.9 s on Node 20 (11.0 s
on Node 24 with a warm compile cache), each step after it 3.1–3.2 s.

## Claude Code 2.1.112

No native Claude Code is built for riscv64. 2.1.112 is its last release in
plain JavaScript (`cli.js`), which runs on any Node, and the driver accepts
it alongside 2.1.311 and later; claude_code_runner's `ClaudeCodeFlags` names what each accepts.
It has no `--safe-mode` or `--restricted`, so the driver leaves both out.
With the rest, a check that planted a CLAUDE.md, `CLAUDE.local.md`,
`.claude/CLAUDE.md`, skills, agents, commands, an output style,
`settings.json` env and hooks, and an `.mcp.json` in the working directory
and its parent found none of them loaded or run, where without those flags
every one did.

Two things it does differently, both handled: it counts the messages so
far in an acknowledgement's `num_turns` where 2.1.326 says 0, and it asks
permission for a tool after the model's message ends rather than as it
streams.

Node 24 from unofficial-builds crashes in Sparkplug on riscv64 unless
started with `--no-sparkplug`, which `NODE_OPTIONS` refuses, and a compile
cache only helps in a folder that outlives a call's home. Both belong in
the `claude` the host gives the driver:

```sh
#!/bin/sh
# --no-sparkplug: Node v24.22.0 and later crash in Sparkplug on riscv64
# (https://github.com/nodejs/unofficial-builds/issues/253). It can go once a
# v24 build carries V8 ec2f506f; until then it is harmless.
NODE_COMPILE_CACHE=/var/cache/claude-code-driver/node exec \
  /opt/node/bin/node --no-sparkplug /opt/claude-code-2.1.112/cli.js "$@"
```

## Sign-ins

`loadSignIns(directory)` reads every file in `directory`, one per model
sign-in, each named for it: the layout of systemd's `LoadCredential=` in
`$CREDENTIALS_DIRECTORY`. A file is exactly:

```json
{"kind": "claude-code-setup-token", "token": "<108 characters from claude setup-token>"}
```

Any other shape stops the service at start, naming what is wrong but never
the token.

## Install

With the Dart SDK:

```
dart pub global activate is_claude_code_driver
```

This puts a `claude_code_driver` command on your `PATH` (in `~/.pub-cache/bin`). It runs the service described below, configured by the environment variables listed there. It needs Claude Code (`claude`) 2.1.311 or later, or 2.1.112, a Claude Code setup token for each sign-in (see Sign-ins above), and a logbook to take calls from. With nothing set, it exits 78 and names the first variable it is missing.

## Running as a driver unit

```
DRIVER_NAME=claude-code-driver \
  LOGBOOK_READ_SOCKET=/run/intersyntactic-logbook-read/logbook.sock \
  LOGBOOK_WRITE_SOCKET=/run/intersyntactic-logbook/logbook.sock \
  CLAUDE_CODE_DRIVER_CLAUDE=/usr/bin/claude \
  CLAUDE_CODE_DRIVER_SPARES=1 \
  dart run is_claude_code_driver:service   # CREDENTIALS_DIRECTORY from LoadCredential=, INVOCATION_ID from systemd
```

`DRIVER_NAME` must be exactly `claude-code-driver`: this program asks only
through Claude Code seats, so it never serves another driver. systemd sets
`INVOCATION_ID`, which names the run in the serving entry. The socket's old
variables, `CLAUDE_CODE_DRIVER_SOCKET` and `CLAUDE_CODE_DRIVER_CALLER`, stop
it at start, so a unit still set up for the socket fails loudly.

These are optional:

- `CLAUDE_CODE_DRIVER_CLAUDE`: the `claude` executable, `claude` on `PATH` when unset.
- `CLAUDE_CODE_DRIVER_SPARES` and `CLAUDE_CODE_DRIVER_LIVE_SESSIONS`: how many spares and live sessions are kept, 0 (none) when unset.
- `CLAUDE_CODE_DRIVER_SPARE_LIFETIME_SECONDS` and `CLAUDE_CODE_DRIVER_SESSION_LIFETIME_SECONDS`: how long each waits before it is ended, 1800 (30 minutes) when unset. A host short of memory can set them lower.

At start the service checks `claude --version` is 2.1.311 or later, or
2.1.112, loads the sign-ins, and prints one line:

```
taking model calls allowed to claude-code-driver from the logbook as uid <uid>, run <run>, claude <version>, model sign-ins: <names>, spares: <n> for <seconds>s, live sessions: <n> for <seconds>s
```

Any configuration it cannot start with exits 78, as does a logbook that
refuses its serving entry or its subscription, which a restart would not
change. SIGTERM and SIGINT close it cleanly once the calls already being
made have their outcomes.

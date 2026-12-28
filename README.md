# is_claude_code_driver

intersyntactic's Claude Code driver: a unit of the `claude-code-driver`
driver that takes each model call the flight director allows it from the
logbook, answers it by running `claude -p` under a Claude Code seat, and
writes the outcome back. Agent loops hold no model credential and have no network;
they propose a call, the flight director decides it, and this driver is the only
piece that reaches Anthropic.

Running Claude Code is done by [claude_code_as_model](https://github.com/enspyrco/claude_code_as_model): the flags and environment below, the stream-json protocol, planting turns one at a time, and the checks that what ran is what was asked. That package depends on nothing of intersyntactic's and adds no text of its own. This driver adds what is intersyntactic's: taking the flight director's allowed calls from the logbook and writing their outcomes, the call's turns, the paragraph after the system prompt, and which `claude`s to keep warm. It checks again that `claude` offered only the tools asked for, so a change in that package can't open one without the driver noticing.

It is named for what it runs: the Claude Code agent, with its own tools,
config dir and a seat licensed to one person. A call by API key would be a
driver of its own.

Much of what follows rests on how Claude Code was seen to behave. The
experiments on Claude Code itself, each with its probe, its raw output and
how sure it is, are in claude_code_as_model's
[experiments/experimental-results.md](https://github.com/enspyrco/claude_code_as_model/blob/main/experiments/experimental-results.md).
The few that test this driver are in
[experiments/experimental-results.md](https://github.com/intersyntactic/claude_code_driver/blob/main/experiments/experimental-results.md)
here.

## No tool ever runs here

`claude -p` is an agent with built-in tools. A call may offer the model
tools of its own, but this driver never runs one: when the model calls
them, the call comes back as a proposal, and whether anything runs is the
flight director's decision, made elsewhere.

Built-in tools are kept off by walls that each hold on their own:

1. **`--tools ""`**: the model is offered no built-in tool.
2. **`--restricted`**: removes the tools that run code (Bash and the rest)
   and WebFetch unless `--tools` names them, so a later Claude Code that
   reads `--tools ""` differently still has none of those.
3. **The init check**: `claude` prints a `system`/`init` event listing the
   tools it offers. Unless that list is exactly the call's own tools, as
   `mcp__tools__<name>`, the driver kills the process. It does the same
   unless nothing but Claude Code's own `system` notices comes before
   init, and unless init lists its tools at all. (2.1.323 prints a
   `system`/`ui_invalidate` notice before `init`.)

The call's tools are offered through one MCP server, `tools`, of the SDK
kind, declared in the `initialize` control request that is the first line
`claude` reads. That request carries the server's handshake and its list of
tools, so Claude Code 2.1.332 connects without asking anything; 2.1.311
asks over its own stdout and the driver answers on its stdin. Either way no
other program runs. `--safe-mode` drops every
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
does not ask for. `ENABLE_TOOL_SEARCH=false` stops Claude Code sending the
model a placeholder tool, `DeferredToolPlaceholder`, that init does not
list.

The full command, from claude_code_as_model's `ClaudeCodeLauncher.arguments`:

```
claude -p --tools "" --restricted --safe-mode --strict-mcp-config \
  --permission-prompt-tool stdio \
  --setting-sources "" --disable-slash-commands --no-session-persistence \
  --input-format stream-json --output-format stream-json --verbose \
  --include-partial-messages --model <model>
```

What the flight director approves is the account and model it grants, and the system
prompt and request the loop wrote to the logbook, each passed verbatim. The
rest of the command line is a constant of this driver's commit. So is the
one paragraph added after the system prompt (below).

## From the logbook

The driver runs is_driver_unit_take_loop: it writes a serving entry naming
its run (systemd's `INVOCATION_ID`), subscribes to the flight director's decisions,
and takes each allow addressed to `claude-code-driver`. A take names the
driver's user and a nonce made fresh for the process, so a call is acted on
at most once per process. Then it:

- reads the call's `model-request` entry and each of its pieces, each from
  the call's own trajectory's chain, checks the joined texts against their
  sha256, and reads the request as `{tools, items}`. Anything that fails
  there is `NothingRan`, since nothing has been sent;
- asks as the grant says: its account and its model;
- writes the outcome after its take.

A call is a read in the take loop's sense: a later process finishes an
earlier one's unfinished call by asking again, at the cost of the account's
allowance for a second ask.

**Effort.** A grant may carry an effort level, the person's choice. The
driver starts `claude` with it as `--effort`, which Claude Code sends to the
API as `output_config.effort`. `ultra` is sent as `max`, the most Claude
Code takes. A level this
driver doesn't know is answered `NothingRan`, and a grant with none leaves
the model's own default, which differs by model. Effort is fixed when a
`claude` starts, so a spare or live session is used only for a call that
sends the same `--effort` (an `ultra` grant and a `max` grant share one).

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
- **Nothing of the driver's own environment** but `PATH`. The account's credential
  goes in as `CLAUDE_CODE_OAUTH_TOKEN`, readable only by the driver's user.
- **The approved bytes, verbatim, then one fixed paragraph.**
  `systemPrompt` goes to Claude Code in the `initialize` control request,
  never to disk, followed by a blank line and this paragraph, which only a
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
- **The request** is is_model_vocabulary's `{tools, items}`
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
  `[tool failed]` or `[refused by the flight director: nothing ran]`. A
  failed or refused one is also marked `is_error`. Since the first line is
  always the driver's, a fetched page that says it was refused can't pass
  for the flight director refusing it. The lines are chat_gpt_driver's own, so a model
  reads results the same way whichever driver serves it.
- **A result's images go after its text**, in order, as image blocks of the
  same `tool_result` (PNG, JPEG, GIF or WebP, as the image's own first
  bytes say). When Claude Code can't process an image, it drops it and
  asks again without saying which. The model's reply may then describe an
  image it never saw, so the call stops partway saying so, and the driver
  logs it.
- **All but the last message are only appended.** A user message goes with
  `shouldQuery: false`, which asks the model nothing; Claude Code
  acknowledges it with a result that spent no time on the API and used no
  model, and only then is the next message written. Written all at once,
  the user messages are queued and run together into the last one, out of
  order. An assistant message is appended at once and carries an id of its
  own: Claude Code joins assistant messages that share an id. The last message is the one the
  model answers. A 50-round history, 201 messages, reached a stand-in
  Messages API byte for byte as written, and writing it took no longer
  than writing 21: the wait is Claude Code's startup.
- **Not `--resume`.** Writing the history as a session transcript for
  `claude --resume` makes Claude Code repair it as it loads. A call left
  without a result is given one, `[Tool call interrupted …]` marked as an
  error, and the real result written after it is dropped. A transcript
  that ends on a user turn is given an assistant turn, "No response
  requested.", that nobody said.
- **The contract test**, in claude_code_as_model
  ([test/claude_code_contract_test.dart](https://github.com/enspyrco/claude_code_as_model/blob/main/test/claude_code_contract_test.dart)),
  runs the installed `claude` against a stand-in Messages API, and checks
  what reaches it: the turns, roles and blocks, a long conversation whole
  and in order, the tool calls and results as real blocks, the tools
  offered exactly, and a reply that calls tools coming back as a proposal
  with the API asked once. Run it for every Claude Code a host is given.
  `shouldQuery` is not documented by Anthropic; this test is what notices
  when a version changes it. Every run
  checks it too: any sign the model was asked before the last message is
  written (a model message starting, any assistant message, or an API
  failure) kills `claude`, stops the call partway and logs an alarm, since
  the model was asked about a request the flight director did not decide. An API
  failure counts because an appended message sends no request, so a failure
  then means Claude Code asked the model anyway (claude_code_as_model's
  experiment 45).
- **Nothing trimmed or re-encoded.** A test hands the driver whitespace at
  both ends, CRLF, a BOM, a NUL and non-ASCII, and checks that what
  `claude` reads equals each string.
- **The logbook holds what was given to `claude -p`**, not the exact wire to
  Anthropic: Claude Code adds context of its own, such as an environment
  note and the date.
- **The text goes out live when the allow says so.** While such a call
  answers, the driver sends its text to the logbook service, which passes it
  to whoever the flight director lets show it and stores none of it. The
  driver never learns who that is.
  - Each message is the whole text so far and replaces the one before. An
    empty one takes back what was shown, as when Claude Code asks again after
    an overload.
  - Messages go one at a time, each at least a second after the last one's
    answer. A lost one is not sent again, since the next holds its text.
  - Every run of a call starts with an empty text, since a process can't tell
    whether an earlier one left text for the same call.
  - A call that fails takes back its text before its outcome, waiting at most
    3 seconds.
  - Text over 64 KiB is not sent live. Blank text alone isn't either.
  - The text is a preview: the outcome holds the whole answer. When the
    logbook refuses a message, the driver logs it and sends no more, and the
    call goes on. With no answer in 2 seconds, it logs the first and goes on
    sending.
- **A reply** is the `result` event's text: a `CutOffModelOutput` when its
  `stop_reason` is `max_tokens` or `model_context_window_exceeded`, a
  `FinishedModelOutput` otherwise. A model message that calls the offered tools
  is a `ProposedToolCalls` instead, read from the stream as it ends: its
  text, each call's id, its name with `mcp__tools__` taken off, and its
  input encoded once by the driver. Its usage is what the message's own
  events report. The stream never names the context window, so its
  `contextWindow` is the one the same account and model's latest whole reply
  named, and null until one has.
- **Usage.** A reply's `ModelUsage` is the last model call of the run
  (the last of `usage.iterations`, or the run's totals when none is
  listed), so its `context` is how full the context was at the end.
  `contextWindow` comes from `modelUsage` for the model asked for. Claude
  Code's own context counts, since the model read it. A result with no
  readable usage gives none.
- **What went wrong decides the outcome.** Until the last message is
  written, Claude Code has asked the model nothing, so a call that fails
  then is `NothingRan`: an unreadable request, an account with no credential, a
  `claude` that does not start, the wrong MCP tools, or built-in tools at
  init while turns are still being appended. Once it is written, the
  request may already have gone, so a failure is `StoppedPartway`, with
  nothing done: an error result (with its words, such as `Not logged in ·
  Please run /login`), `claude` exiting with no result, the time limit, a
  summarised conversation, a call to a tool not offered, or built-in tools
  at init (which is logged as an alarm). A cut-off reply is still `Ran`.
- **Ten minutes** at most, then the process is killed.
- The account is chosen per call. Concurrent calls share its limits.

## Spares

Starting Claude Code can cost more than the call: on a slow board it took
14 s to answer a stand-in API that replies at once, and about 1 s from a
spare ([experiment 46](experiments/experimental-results.md#46-startup_on_a_slow_board)). With `spares: n` the driver starts the
next `claude` before its call arrives and leaves it waiting on stdin, so the
call only writes its messages.

- **A spare is one call's `claude`**, with its own home and config, used
  once and deleted, as a call started on demand would be. One long-lived
  session for every call would carry each call's turns into the next.
- **It belongs to one account, model, system prompt and set of tools**,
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
- **Each spare that ends unused is logged**, with its account and model,
  how long it waited and why: `nick-claude-team claude-haiku-5-5: ended a
  kept spare that waited 30 min 0 s: it reached its lifetime`. The other
  reasons are `claude code had exited`, `more were kept than allowed` and
  `a new spare replaced it`. `close()` ends spares without a line.
- **The token waits with it.** A spare holds the account's credential in its
  environment the way a running call does, in a folder only the driver's
  user can enter.

A call's replacement spare starts while the call runs, and the two share
the host's cores.

## Live sessions

A loop asks for each step of a trajectory with the whole history again.
With `liveSessions: n` the driver keeps the `claude` that answered a step
running, and writes the next step into it as only its new turns, so no step
after the first starts Claude Code.

- **Only an exact continuation continues.** A call goes to an idle session
  when it has the session's account, model, system prompt and tools, and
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
  call comes. Each holds the account's credential as a spare does.
- A session that ends without being continued is logged with its account
  and model, how long it was idle and why: `… ended a kept session that
  waited 30 min 0 s: it reached its lifetime`, or `claude code had
  exited`, or `more were kept than allowed`. `close()` ends sessions
  without a line.

On a slow board, a trajectory's first step took 16.9 s and each step after
it 3.1–3.2 s, against a stand-in API answering after 3 s ([experiment 46](experiments/experimental-results.md#46-startup_on_a_slow_board)).

## Claude Code versions

The driver runs Claude Code 2.1.311 or later, which has every flag above.
No native Claude Code is built for riscv64, so a host without one, such as
a VisionFive 2, sends its model calls through the logbook to a driver on a
host that has one.

## Credentials

`loadCredentials(directory)` reads every file in `directory`, one
credential per account, each named for its account: the layout of systemd's `LoadCredential=` in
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

This puts a `claude_code_driver` command on your `PATH` (in `~/.pub-cache/bin`). It runs the service described below, configured by the environment variables listed there. It needs Claude Code (`claude`) 2.1.311 or later, a Claude Code setup token for each account (see Credentials above), and a logbook to take calls from. With nothing set, it exits 78 and names the first variable it is missing.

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

At start the service checks `claude --version` is 2.1.311 or later, loads the credentials, and prints one line:

```
taking model calls allowed to claude-code-driver from the logbook as uid <uid>, run <run>, claude <version>, accounts: <names>, spares: <n> for <seconds>s, live sessions: <n> for <seconds>s
```

Any configuration it cannot start with exits 78, as does a logbook that
refuses its serving entry or its subscription, which a restart would not
change. SIGTERM and SIGINT close it cleanly once the calls already being
made have their outcomes.

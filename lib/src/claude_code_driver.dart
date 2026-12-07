import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart';
import 'package:claude_code_runner/claude_code_runner.dart' as runner;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';

import 'claude_messages.dart';

/// The Claude Code driver: a service on a Unix socket that asks the model
/// through claude_code_runner, signed in as the seat the call names, with
/// every built-in tool switched off, for the airlock's user alone.
///
/// A caller connects, writes one call as JSON and closes its side:
///
///     {"signIn":"…","model":"…","systemPrompt":"…","request":"…"}
///
/// The driver answers one JSON line per message and closes: any number of
/// `{"kind":"reported","progress":…}` while the reply streams, then one
/// `{"kind":"finished","outcome":…}`, the `Outcome<ModelReply>`. Who is
/// calling is read from the socket as the kernel reports it, never from the
/// call. It runs as its own user, so a seat's token is readable by this
/// process and no other.
///
/// One call is one model turn. Its `request` is read by [requestOf]: the
/// tools offered and the turns so far, which [messagesOf] turns into the
/// runner's messages. The runner offers the tools and never runs them: a
/// model that calls one is returned as [ProposedToolCalls]. The
/// `systemPrompt` is followed by a blank line and [aboutClaudeCode]. No turn
/// names a model, so the model is only ever the one decided.
///
/// What the driver decides on its own is which `claude`s to keep warm:
/// spares started ahead of a call, and live sessions kept after one.
///
/// The logbook holds what was given to `claude -p`, not the exact wire to
/// Anthropic: Claude Code adds context of its own.
final class ClaudeCodeDriver {
  ClaudeCodeDriver._(
    this._signIns,
    this._launcher,
    this._limit,
    this._spares,
    this._spareLifetime,
    this._liveSessions,
    this._sessionLifetime,
    this._clock,
    this._log,
    this._socketUserCheck,
    this._socket,
    this._server,
    this._work,
  );

  /// Listens on [socket] for the user [caller] alone, asking the model as
  /// the seats in [signIns]. [claude] is the `claude` executable, by path or
  /// by name on [path], and [flags] the ones it accepts; [limit] is how long
  /// one call may run; [socketUserReader] reads each caller's user from the
  /// kernel, the running kernel's by default. A socket file nothing listens
  /// on is replaced.
  ///
  /// [spares] is how many combinations of sign-in, model, system prompt and
  /// tools are kept warm: after a call, a `claude` for the same four is
  /// started and left waiting, so the next such call skips Claude Code's
  /// startup. None by default. A spare older than [spareLifetime] by
  /// [clock], or one that has exited, is replaced instead of used.
  ///
  /// [liveSessions] is how many `claude`s are kept running after a call
  /// they finished, so the next step of the same trajectory is written into
  /// one as only its new turns: when that call's turns are exactly the
  /// ones the session holds, its reply, and one or more new user turns.
  /// Any other call starts afresh. None by default, so each call is a
  /// `claude` of its own. A session idle for [sessionLifetime] is ended.
  ///
  /// [createCallFolder] makes the folder each `claude` keeps its home,
  /// config and system prompt in, a new one in the system temp folder by
  /// default.
  static Future<ClaudeCodeDriver> start(
    Map<ModelSignInName, runner.ClaudeCodeSignIn> signIns, {
    required UserId caller,
    required File socket,
    required runner.ClaudeCodeFlags flags,
    String claude = 'claude',
    String? path,
    Duration limit = const Duration(minutes: 10),
    int spares = 0,
    Duration spareLifetime = const Duration(minutes: 30),
    int liveSessions = 0,
    Duration sessionLifetime = const Duration(minutes: 30),
    DateTime Function() clock = DateTime.now,
    Future<Directory> Function() createCallFolder = newFolderInSystemTemp,
    void Function(String line)? log,
    SocketUserReader? socketUserReader,
  }) async {
    if (spares < 0) throw ArgumentError.value(spares, 'spares', 'negative');
    if (liveSessions < 0) {
      throw ArgumentError.value(liveSessions, 'liveSessions', 'negative');
    }
    final server = await _bind(socket);
    final work = await Directory.systemTemp.createTemp(workingFolderPrefix);
    final say = log ?? _silent;
    final driver = ClaudeCodeDriver._(
      Map.unmodifiable(signIns),
      runner.ClaudeCodeLauncher(
        flags: flags,
        workingFolder: work,
        executable: claude,
        path: path,
        createProcessFolder: createCallFolder,
        clock: clock,
        log: say,
      ),
      limit,
      spares,
      spareLifetime,
      liveSessions,
      sessionLifetime,
      clock,
      say,
      SocketUserCheck.only(caller, reader: socketUserReader),
      socket,
      server,
      work,
    );
    driver._server.listen(driver._serve);
    return driver;
  }

  final Map<ModelSignInName, runner.ClaudeCodeSignIn> _signIns;

  /// How every `claude` is started: the executable, its flags, the working
  /// folder, the call folder and the log.
  final runner.ClaudeCodeLauncher _launcher;

  /// How many combinations of sign-in, model, system prompt and tools keep
  /// a spare, and how long one may wait before it is replaced.
  final int _spares;
  final Duration _spareLifetime;
  final DateTime Function() _clock;

  /// A new folder in the system temp folder, named for a call.
  static Future<Directory> newFolderInSystemTemp() =>
      Directory.systemTemp.createTemp('claude-code-call');

  /// The waiting spares, least recently used first.
  final _waiting = <_KeepKey, _Kept<runner.WaitingClaude>>{};

  /// How many idle `claude`s are kept for their trajectory's next step, and
  /// how long one may wait for it.
  final int _liveSessions;
  final Duration _sessionLifetime;

  /// The idle sessions, least recently used first.
  final _idle = <_Kept<runner.AnsweredClaude>>[];

  /// Each seat and model's context window, as its latest whole reply said.
  /// Claude Code names the window only in a run's result, so a proposal of
  /// tools, which ends before one, is given the window remembered here.
  final _contextWindows = <(ModelSignInName, ModelName), int>{};

  var _closed = false;

  /// How long one call may run before it is killed.
  final Duration _limit;

  /// Where a failed call's stderr, unreadable lines, alarms and refused
  /// peers go: for whoever runs the driver, not the logbook. Never the token.
  final void Function(String line) _log;

  final SocketUserCheck _socketUserCheck;
  final File _socket;
  final ServerSocket _server;

  /// The working directory of every `claude`, empty and the same for all:
  /// Claude Code writes its path near the start of every request, so one
  /// path for every call keeps the requests' starts alike, which is what
  /// the prompt cache matches on. With every tool off, nothing is written
  /// here.
  final Directory _work;

  /// How [_work]'s name starts. Claude Code tells the model this path, so
  /// the name says what the folder is to the model, not which program made
  /// it.
  static const workingFolderPrefix = 'empty-folder-no-tool-can-reach-';

  /// What the driver adds after the system prompt it is given: what is
  /// true of a call carried by Claude Code, which no other route shares.
  static const aboutClaudeCode =
      'This call is carried by Claude Code, run with all of its own tools '
      'turned off. The line saying you are a Claude agent built on '
      "Anthropic's Claude Agent SDK comes from Claude Code. Its notes about "
      'a working directory, shell and operating system describe the machine '
      'Claude Code runs on, which you cannot use.';

  static void _silent(String _) {}

  /// A whole trajectory rendered as text fits well inside this.
  static const maxCall = 16 << 20;

  static Future<ServerSocket> _bind(File socket) async {
    final address = InternetAddress(
      socket.path,
      type: InternetAddressType.unix,
    );
    if (socket.existsSync()) {
      try {
        (await Socket.connect(address, 0)).destroy();
        throw StateError('a service is already listening on ${socket.path}');
      } on SocketException {
        socket.deleteSync();
      }
    }
    return ServerSocket.bind(address, 0);
  }

  /// Stops listening and ends every spare and idle session, deleting its
  /// folder. A call still running ends its `claude` when it finishes.
  Future<void> close() async {
    _closed = true;
    await _server.close();
    if (_socket.existsSync()) _socket.deleteSync();
    final ending = [..._waiting.values, ..._idle];
    _waiting.clear();
    _idle.clear();
    await Future.wait([for (final kept in ending) kept.end()]);
    await _work.delete(recursive: true);
  }

  /// Carries out one call from [socket]. Nothing that goes wrong in it may
  /// escape: the server drops this future, so an escaped error would end
  /// the process and every other call with it.
  Future<void> _serve(Socket socket) async {
    // A write to a caller that has gone fails here, not in `add`.
    final callerGone = Completer<void>();
    unawaited(
      socket.done.then(
        (_) {},
        onError: (Object _) {
          if (!callerGone.isCompleted) callerGone.complete();
        },
      ),
    );
    try {
      switch (_socketUserCheck.decide(socket)) {
        case Allowed():
          break;
        case final refused && (NotAllowed() || Unread()):
          _log('refused a peer: $refused');
          socket.destroy();
          return;
      }
      final bytes = BytesBuilder(copy: false);
      var tooLarge = false;
      await for (final chunk in socket) {
        if (bytes.length + chunk.length > maxCall) {
          tooLarge = true;
          break;
        }
        bytes.add(chunk);
      }
      if (tooLarge) {
        _write(socket, const Finished(NothingRan('call too large')));
        await socket.close();
        return;
      }
      final ModelCall call;
      try {
        call = ModelCall.fromJson(
          decodeJsonRefusingDuplicateKeysAndUnsafeIntegers(
            utf8.decode(bytes.takeBytes(), allowMalformed: true),
          ),
        );
      } on FormatException catch (e) {
        _write(socket, Finished(NothingRan('not a call: ${e.message}')));
        await socket.close();
        return;
      }
      final outcome = await _ask(
        call.signIn,
        call.model,
        call.systemPrompt,
        call.request,
        report: (piece) => _write(socket, Reported(piece)),
        callerGone: callerGone.future,
      );
      _write(socket, Finished(outcome));
      await socket.close();
    } on SocketException {
      socket.destroy();
    } on Object catch (e) {
      final why = 'the driver failed: ${_clip('$e')}';
      _log('ALARM: $why');
      try {
        _write(
          socket,
          Finished(StoppedPartway<ModelReply>(why: why, done: null)),
        );
        await socket.close();
      } on Object {
        socket.destroy();
      }
    }
  }

  static void _write(
    Socket socket,
    ProgramMessage<ReplyArriving, ModelReply> message,
  ) => socket.add(
    utf8.encode(
      '${jsonEncode(encodeProgramMessage(message, (p) => p.toJson(), (r) => r.toJson()))}\n',
    ),
  );

  Future<Outcome<ModelReply>> _ask(
    ModelSignInName signIn,
    ModelName model,
    String systemPrompt,
    String text, {
    required void Function(ReplyArriving piece) report,
    required Future<void> callerGone,
  }) async {
    final secret = _signIns[signIn];
    if (secret == null) return NothingRan('no model sign-in $signIn');
    final ModelRequest request;
    final List<runner.ClaudeMessage> messages;
    try {
      request = requestOf(text);
      messages = messagesOf(request.turns);
    } on FormatException catch (e) {
      return NothingRan('not a request: ${e.message}');
    }
    final List<runner.OfferedTool> tools;
    try {
      tools = [for (final tool in request.tools) offeredToolOf(tool)];
    } on FormatException catch (e) {
      return NothingRan(e.message);
    }
    final claudeModel = runner.ClaudeModel.parse(model.value);
    if (claudeModel == null) {
      return NothingRan('model $model cannot be passed to claude code');
    }
    final setup = runner.ClaudeCodeSetup(
      signIn: secret,
      model: claudeModel,
      systemPrompt: '$systemPrompt\n\n$aboutClaudeCode',
      tools: tools,
    );
    final key = (signIn, setup);
    final call = '$signIn $model';
    void log(String line) => _log('$call: $line');
    final keep = _liveSessions > 0 && !_closed;

    final runner.RunEnded ended;
    if (_continuable(key, messages) case (final session, final said)) {
      ended = await session.run(
        said,
        deadline: _limit,
        keepAfterAnswer: keep,
        onText: (piece) => report(ReplyArriving(piece)),
        stop: callerGone,
        log: log,
      );
    } else {
      final runner.WaitingClaude claude;
      if (_takeSpare(key) case final spare?) {
        claude = spare;
      } else {
        switch (await runner.WaitingClaude.start(setup, _launcher)) {
          case runner.Started(claude: final started):
            claude = started;
          case runner.NotStarted(:final why):
            return NothingRan(why);
          case runner.NotStartedFolderLeft(:final why):
            log(why);
            return StoppedPartway(why: why, done: null);
        }
      }
      if (_spares > 0) unawaited(_keepSpare(key));
      final (planted, question) = switch (messages) {
        [...final planted, final runner.UserMessage question] => (
          planted,
          question,
        ),
        _ => throw StateError(
          'messagesOf ended a request on the agent\'s side',
        ),
      };
      ended = await claude.run(
        planted,
        question,
        deadline: _limit,
        keepAfterAnswer: keep,
        onText: (piece) => report(ReplyArriving(piece)),
        stop: callerGone,
        log: log,
      );
    }

    final (:result, :initTools, :folderLeft) = ended;
    final offered = {for (final tool in tools) tool.name.offered};
    // The runner checks this too; the driver checks again, so a change in
    // the runner can't open a tool without the driver noticing.
    if (initTools != null &&
        !_same(initTools.toSet(), offered) &&
        (result is runner.Answered || result is runner.ToolsProposed)) {
      final why = 'claude code offered tools: ${initTools.join(' ')}';
      log('ALARM: $why, and the runner let it through');
      if (result case runner.Answered(kept: final kept?)) {
        await kept.end();
      }
      return StoppedPartway(why: why, done: null);
    }
    if (result case runner.Answered(
      usage: runner.RunUsage(contextWindow: final window?),
    )) {
      _contextWindows[(signIn, model)] = window;
    }
    final outcome = _outcomeOf(result, _contextWindows[(signIn, model)]);
    if (result case runner.Answered(kept: final kept?)) {
      if (_closed) {
        await kept.end();
      } else {
        _keepSession(_Kept(kept, key, _clock()));
      }
    }
    if (folderLeft != null) {
      return StoppedPartway(
        why: 'claude\'s folder ${folderLeft.path} could not be deleted',
        done: switch (outcome) {
          Ran(:final output) => output,
          NothingRan() || StoppedPartway() => null,
        },
      );
    }
    return outcome;
  }

  /// [result] as the outcome the airlock reads. [window] is the context
  /// window remembered for the call's seat and model, given to a proposal
  /// of tools, whose run ends before Claude Code says it.
  static Outcome<ModelReply> _outcomeOf(runner.RunResult result, int? window) =>
      switch (result) {
        runner.Answered(:final text, :final usage, :final stop) => Ran(
          switch (stop) {
            runner.AnswerStop.finished => FinishedReply(
              text: text,
              usage: _usage(usage, null),
            ),
            runner.AnswerStop.cutOff => CutOffReply(
              text: text,
              usage: _usage(usage, null),
            ),
          },
        ),
        runner.ToolsProposed(:final text, :final calls, :final usage) =>
          _proposed(text, calls, _usage(usage, window)),
        runner.Refused(:final why) => StoppedPartway(
          why: 'claude: ${_words(why)}',
          done: null,
        ),
        runner.Failed(:final why, asked: true) => StoppedPartway(
          why: why,
          done: null,
        ),
        runner.Failed(:final why, asked: false) => NothingRan(why),
        runner.DeadlineHit(:final deadline, :final asked) =>
          asked
              ? StoppedPartway(
                  why: 'timed out after ${deadline.inSeconds}s',
                  done: null,
                )
              : NothingRan('timed out after ${deadline.inSeconds}s'),
      };

  /// The tools the model called, as is_model_vocabulary's calls; a call
  /// that can't be one stops the call, the model having been asked.
  static Outcome<ModelReply> _proposed(
    String text,
    List<runner.ToolCall> calls,
    ModelUsage? usage,
  ) {
    final proposed = <ToolCall>[];
    for (final call in calls) {
      final id = ToolCallId.parse(call.id.value);
      final input = ToolInput.parse(jsonEncode(call.input));
      if (id == null || input == null) {
        return StoppedPartway(
          why: 'the model called ${call.name} with an unreadable id or input',
          done: null,
        );
      }
      proposed.add(
        ToolCall(
          id: id,
          name: CalledToolName.fromSent(call.name.value),
          input: input,
        ),
      );
    }
    return Ran(ProposedToolCalls(text: text, calls: proposed, usage: usage));
  }

  /// [usage] as is_model_vocabulary's, with [window] when it names none.
  static ModelUsage? _usage(runner.RunUsage? usage, int? window) =>
      switch (usage) {
        null => null,
        runner.RunUsage(
          :final input,
          :final cacheRead,
          :final output,
          :final cacheCreation,
          :final contextWindow,
        ) =>
          ModelUsage(
            input: input,
            cacheRead: cacheRead,
            output: output,
            cacheCreation: cacheCreation,
            contextWindow: contextWindow ?? window,
          ),
      };

  /// The idle session [messages] continue, taken from the idle ones, with
  /// what the person said since its reply; null when none does. A session
  /// continues only a call for its [key] whose messages begin with exactly
  /// the ones it holds, its reply among them, and go on with one message of
  /// the person's text. Sessions past their lifetime, or that exited, are
  /// ended on the way.
  (runner.AnsweredClaude, List<runner.TextBlock>)? _continuable(
    _KeepKey key,
    List<runner.ClaudeMessage> messages,
  ) {
    final now = _clock();
    for (final session in [..._idle]) {
      final stale = !now.isBefore(session.since.add(_sessionLifetime));
      if (session.claude.hasExited || stale) {
        _idle.remove(session);
        final why = session.claude.hasExited
            ? _KeptEnded.exited
            : _KeptEnded.lifetime;
        unawaited(_endKept(session, _KeptAs.session, why));
      }
    }
    for (final session in _idle.reversed) {
      final held = session.claude.held;
      if (session.key != key || messages.length != held.length + 1) continue;
      if (!_begins(messages, held)) continue;
      // Only the person's words: a tool result can't follow a whole answer.
      if (messages.last case runner.UserMessage(:final blocks)
          when !blocks.every((block) => block is runner.TextBlock)) {
        continue;
      }
      final said = switch (messages.last) {
        runner.UserMessage(:final blocks) => [
          for (final block in blocks)
            if (block case final runner.TextBlock text) text,
        ],
        runner.AssistantMessage() => const <runner.TextBlock>[],
      };
      if (said.isEmpty) continue;
      _idle.remove(session);
      session.cancelExpiry();
      return (session.claude, said);
    }
    return null;
  }

  /// Keeps [session] for its trajectory's next step, ending the least
  /// recently used beyond [_liveSessions].
  void _keepSession(_Kept<runner.AnsweredClaude> session) {
    _idle.add(session);
    session.expireAfter(_sessionLifetime, () {
      if (_idle.remove(session)) {
        unawaited(_endKept(session, _KeptAs.session, _KeptEnded.lifetime));
      }
    });
    while (_idle.length > _liveSessions) {
      unawaited(
        _endKept(_idle.removeAt(0), _KeptAs.session, _KeptEnded.tooMany),
      );
    }
  }

  /// The waiting spare for [key] if it can still be used, taking it from
  /// the waiting ones; null when there is none to use.
  runner.WaitingClaude? _takeSpare(_KeepKey key) {
    final spare = _waiting.remove(key);
    if (spare == null) return null;
    final stale = !_clock().isBefore(spare.claude.started.add(_spareLifetime));
    if (!spare.claude.hasExited && !stale) {
      spare.cancelExpiry();
      return spare.claude;
    }
    final why = spare.claude.hasExited
        ? _KeptEnded.exited
        : _KeptEnded.lifetime;
    unawaited(_endKept(spare, _KeptAs.spare, why));
    return null;
  }

  /// Whether [messages] begins with exactly [held].
  static bool _begins(
    List<runner.ClaudeMessage> messages,
    List<runner.ClaudeMessage> held,
  ) {
    if (messages.length < held.length) return false;
    for (var i = 0; i < held.length; i++) {
      if (messages[i] != held[i]) return false;
    }
    return true;
  }

  /// Starts a spare for [key] and leaves it waiting, ending the one it
  /// replaces and the least recently used beyond [_spares].
  Future<void> _keepSpare(_KeepKey key) async {
    final (signIn, setup) = key;
    final runner.WaitingClaude claude;
    switch (await runner.WaitingClaude.start(setup, _launcher)) {
      case runner.Started(claude: final started):
        claude = started;
      case runner.NotStarted(:final why) ||
          runner.NotStartedFolderLeft(:final why):
        _log('$signIn ${setup.model}: no spare: $why');
        return;
    }
    final spare = _Kept(claude, key, _clock());
    if (_closed) return spare.end();
    final replaced = _waiting.remove(key);
    _waiting[key] = spare;
    spare.expireAfter(_spareLifetime, () {
      if (_waiting[key] != spare) return;
      _waiting.remove(key);
      unawaited(_endKept(spare, _KeptAs.spare, _KeptEnded.lifetime));
    });
    final ending = [
      if (replaced != null)
        _endKept(replaced, _KeptAs.spare, _KeptEnded.replaced),
    ];
    while (_waiting.length > _spares) {
      final oldest = _waiting.remove(_waiting.keys.first)!;
      ending.add(_endKept(oldest, _KeptAs.spare, _KeptEnded.tooMany));
    }
    await Future.wait(ending);
  }

  static bool _same(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  static String _clip(String s) =>
      s.length <= 2000 ? s : '${s.substring(0, 2000)}…';

  /// A refusal is kept for good, so a few words, not a body.
  static String _words(String text) =>
      text.length <= 200 ? text : '${text.substring(0, 200)}…';

  /// Ends [kept], which no call has taken, and logs why and how long it
  /// waited.
  Future<void> _endKept(
    _Kept<runner.HeldClaude> kept,
    _KeptAs keptAs,
    _KeptEnded why,
  ) {
    final (signIn, setup) = kept.key;
    final waited = _clock().difference(kept.since);
    final minutes = waited.inMinutes;
    final seconds = waited.inSeconds % 60;
    _log(
      '$signIn ${setup.model}: ended a kept ${keptAs.name} that waited '
      '$minutes min $seconds s: ${why.reason}',
    );
    return kept.end();
  }
}

/// Which spares and sessions a call can use: they share its sign-in and
/// the runner's setup (secret, model, system prompt and tools), all fixed
/// when `claude` starts.
typedef _KeepKey = (ModelSignInName, runner.ClaudeCodeSetup);

/// A `claude` the driver keeps for a later call: a spare or a live
/// session, since when it has waited, and its lifetime's timer.
final class _Kept<C extends runner.HeldClaude> {
  _Kept(this.claude, this.key, this.since);

  final C claude;
  final _KeepKey key;
  final DateTime since;

  /// Ends it once it has waited its lifetime: a kept `claude` holds memory
  /// and its seat's token whether or not another call comes.
  Timer? _expiry;

  /// Runs [expire] after [lifetime] unless it is taken or ended first.
  void expireAfter(Duration lifetime, void Function() expire) {
    _expiry?.cancel();
    _expiry = Timer(lifetime, expire);
  }

  /// Taken for a call: it no longer expires.
  void cancelExpiry() => _expiry?.cancel();

  /// Ends it at once, deleting its folder.
  Future<void> end() {
    cancelExpiry();
    return claude.end();
  }
}

/// What a `claude` was kept as.
enum _KeptAs { session, spare }

/// Why a kept `claude` was ended before a call took it.
enum _KeptEnded {
  lifetime('it reached its lifetime'),
  exited('claude code had exited'),
  tooMany('more were kept than allowed'),
  replaced('a new spare replaced it');

  const _KeptEnded(this.reason);

  final String reason;
}

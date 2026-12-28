import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:is_account_vocabulary/is_account_vocabulary.dart';
import 'package:checked_json/checked_json.dart'
    show replaceNonInterchangeCharacters;
import 'package:claude_code_as_model/claude_code_as_model.dart' as claude_code;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';

import 'claude_messages.dart';

/// The Claude Code driver's asking: each call goes to the model through
/// claude_code_as_model, under the account the call names, with every
/// built-in tool switched off. The calls come from the logbook, as the flight
/// director allows them (see `takeLoopOfAllowedModelCalls`). It runs as its
/// own user, so an account's credential is readable by this process and no other.
///
/// One call is one model turn: the tools offered and the items so far, which
/// [messagesOf] turns into claude_code_as_model's messages. A request offering
/// a tool by name alone is refused. claude_code_as_model offers the tools and
/// never runs them: a model that calls one is returned as [ProposedToolCalls].
/// The `systemPrompt` is followed by a blank line and [aboutClaudeCode]. No
/// turn names a model, so the model is only ever the one decided.
///
/// What the driver decides on its own is which `claude`s to keep warm:
/// spares started ahead of a call, and live sessions kept after one.
///
/// The logbook holds what was given to `claude -p`, not the exact wire to
/// Anthropic: Claude Code adds context of its own.
final class ClaudeCodeDriver {
  ClaudeCodeDriver._(
    this._credentials,
    this._launcher,
    this._limit,
    this._spares,
    this._spareLifetime,
    this._liveSessions,
    this._sessionLifetime,
    this._clock,
    this._log,
    this._work,
  );

  /// Asks the model as the accounts in [credentials]. [claude] is the `claude`
  /// executable, by path or by name on [path], 2.1.311 or later; [limit] is
  /// how long one call may run.
  ///
  /// [spares] is how many combinations of account, model, system prompt and
  /// tools are kept warm: after a call, a `claude` for the same four is
  /// started and left waiting, so the next such call skips Claude Code's
  /// startup. None by default. A spare older than [spareLifetime] by
  /// [clock], or one that has exited, is replaced instead of used.
  ///
  /// [liveSessions] is how many `claude`s are kept running after a call
  /// they finished, so the next step of the same trajectory is written into
  /// one as only its new items: when that call's items are exactly the
  /// ones the session holds, its reply, and one or more new user items.
  /// Any other call starts afresh. None by default, so each call is a
  /// `claude` of its own. A session idle for [sessionLifetime] is ended.
  ///
  /// [createCallFolder] makes the folder each `claude` keeps its home,
  /// config and system prompt in, a new one in the system temp folder by
  /// default.
  static Future<ClaudeCodeDriver> start(
    Map<Account, claude_code.ClaudeCodeCredential> credentials, {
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
  }) async {
    if (spares < 0) throw ArgumentError.value(spares, 'spares', 'negative');
    if (liveSessions < 0) {
      throw ArgumentError.value(liveSessions, 'liveSessions', 'negative');
    }
    final work = await Directory.systemTemp.createTemp(workingFolderPrefix);
    final say = log ?? _silent;
    return ClaudeCodeDriver._(
      Map.unmodifiable(credentials),
      claude_code.ClaudeCodeLauncher(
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
      work,
    );
  }

  final Map<Account, claude_code.ClaudeCodeCredential> _credentials;

  /// How every `claude` is started: the executable, its flags, the working
  /// folder, the call folder and the log.
  final claude_code.ClaudeCodeLauncher _launcher;

  /// How many combinations of account, model, system prompt and tools keep
  /// a spare, and how long one may wait before it is replaced.
  final int _spares;
  final Duration _spareLifetime;
  final DateTime Function() _clock;

  /// A new folder in the system temp folder, named for a call.
  static Future<Directory> newFolderInSystemTemp() =>
      Directory.systemTemp.createTemp('claude-code-call');

  /// The waiting spares, least recently used first.
  final _waiting = <_KeepKey, _Kept<claude_code.WaitingClaude>>{};

  /// How many idle `claude`s are kept for their trajectory's next step, and
  /// how long one may wait for it.
  final int _liveSessions;
  final Duration _sessionLifetime;

  /// The idle sessions, least recently used first.
  final _idle = <_Kept<claude_code.AnsweredClaude>>[];

  /// Each account and model's context window, as its latest whole reply said.
  /// Claude Code names the window only in a run's result, so a proposal of
  /// tools, which ends before one, is given the window remembered here.
  final _contextWindows = <(Account, ModelName), int>{};

  var _closed = false;

  /// How long one call may run before it is killed.
  final Duration _limit;

  /// Where a failed call's stderr, unreadable lines and alarms go: for
  /// whoever runs the driver, not the logbook. Never the token.
  final void Function(String line) _log;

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

  /// Ends every spare and idle session, deleting its folder. A call still
  /// running ends its `claude` when it finishes.
  Future<void> close() async {
    _closed = true;
    final ending = [..._waiting.values, ..._idle];
    _waiting.clear();
    _idle.clear();
    await Future.wait([for (final kept in ending) kept.end()]);
    await _work.delete(recursive: true);
  }

  /// Asks [model] as [account] at [effort], given [systemPrompt] and
  /// [request]. No [effort] is the model's own default. The reply comes
  /// whole in the outcome. [onText] is given its text as it arrives, a
  /// preview only: [onTextRetracted] is called when all of it so far is
  /// withdrawn, as when Claude Code asks the model again after an overload.
  ///
  /// Nothing that goes wrong in it escapes: an error it doesn't expect is
  /// logged as an alarm and answered [StoppedPartway], since the model may
  /// have been asked. Thrown, it would end the driver process, and the
  /// next one would ask again.
  Future<Outcome<ModelOutput>> ask(
    Account account,
    ModelName model,
    String systemPrompt,
    ModelRequest request, {
    Effort? effort,
    void Function(String text)? onText,
    void Function()? onTextRetracted,
  }) async {
    try {
      return await _ask(
        account,
        model,
        systemPrompt,
        request,
        effort: effort,
        onText: onText,
        onTextRetracted: onTextRetracted,
      );
    } on Object catch (e) {
      final why = 'the driver failed: ${_clip('$e')}';
      _log('ALARM: $why');
      return StoppedPartway(why: why, done: null);
    }
  }

  Future<Outcome<ModelOutput>> _ask(
    Account account,
    ModelName model,
    String systemPrompt,
    ModelRequest request, {
    required Effort? effort,
    required void Function(String text)? onText,
    required void Function()? onTextRetracted,
  }) async {
    final credential = _credentials[account];
    if (credential == null) return NothingRan('no credential for $account');
    if (request.namedTools.isNotEmpty) {
      return const NothingRan('not a request: $namedToolsRefused');
    }
    final List<claude_code.ClaudeMessage> messages;
    try {
      messages = messagesOf(request.items);
    } on FormatException catch (e) {
      return NothingRan('not a request: ${e.message}');
    }
    final List<claude_code.OfferedTool> tools;
    try {
      tools = [for (final tool in request.tools) offeredToolOf(tool)];
    } on FormatException catch (e) {
      return NothingRan(e.message);
    }
    final claudeModel = claude_code.ClaudeModel.parse(model.value);
    if (claudeModel == null) {
      return NothingRan('model $model cannot be passed to claude code');
    }
    final claude_code.ClaudeCodeEffort? claudeEffort;
    if (effort == null) {
      claudeEffort = null;
    } else {
      claudeEffort = _claudeCodeEfforts[effort];
      if (claudeEffort == null) {
        return NothingRan('effort $effort cannot be passed to claude code');
      }
    }
    final setup = claude_code.ClaudeCodeSetup(
      credential: credential,
      model: claudeModel,
      effort: claudeEffort,
      systemPrompt: '$systemPrompt\n\n$aboutClaudeCode',
      tools: tools,
    );
    final key = (account, setup);
    final call = '$account $model';
    void log(String line) => _log('$call: $line');
    final keep = _liveSessions > 0 && !_closed;

    final claude_code.RunEnded ended;
    if (_continuable(key, messages) case (final session, final said)) {
      ended = await session.run(
        said,
        deadline: _limit,
        keepAfterAnswer: keep,
        stop: null,
        onText: onText,
        onTextRetracted: onTextRetracted,
        log: log,
      );
    } else {
      final claude_code.WaitingClaude claude;
      if (_takeSpare(key) case final spare?) {
        claude = spare;
      } else {
        switch (await claude_code.WaitingClaude.start(setup, _launcher)) {
          case claude_code.Started(claude: final started):
            claude = started;
          case claude_code.NotStarted(:final why):
            return NothingRan(_kept(why));
          case claude_code.NotStartedFolderLeft(:final why):
            log(why);
            return StoppedPartway(why: _kept(why), done: null);
        }
      }
      if (_spares > 0) {
        _inBackground(
          () => _keepSpare(key),
          '$account $model: keeping a spare',
        );
      }
      final (planted, question) = switch (messages) {
        [...final planted, final claude_code.UserMessage question] => (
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
        stop: null,
        onText: onText,
        onTextRetracted: onTextRetracted,
        log: log,
      );
    }

    final (:result, :initTools, :folderLeft) = ended;
    final offered = {for (final tool in tools) tool.name.offered};
    // claude_code_as_model checks this too; the driver checks again, so a
    // change in claude_code_as_model can't open a tool without the driver
    // noticing.
    final toolsNotOffered =
        initTools != null &&
        !_same(initTools.toSet(), offered) &&
        (result is claude_code.Answered || result is claude_code.ToolsProposed);
    final removed = _imagesRemoved(result);
    final Outcome<ModelOutput> outcome;
    if (toolsNotOffered) {
      final why = _kept('claude code offered tools: ${initTools.join(' ')}');
      log('ALARM: $why, and claude_code_as_model let it through');
      outcome = StoppedPartway(why: why, done: null);
    } else if (removed != null) {
      // Claude Code dropped an image it could not process and asked again
      // without saying which, so the reply may describe an image the model
      // never saw.
      final why =
          'claude code removed an image it could not process '
          '(${removed.wire ?? 'no reason given'}), so the model answered '
          'without it';
      log(why);
      outcome = StoppedPartway(why: why, done: null);
    } else {
      if (result case claude_code.Answered(
        usage: claude_code.RunUsage(contextWindow: final window?),
      )) {
        _contextWindows[(account, model)] = window;
      }
      outcome = _outcomeOf(result, _contextWindows[(account, model)]);
    }
    if (result case claude_code.Answered(kept: final kept?)) {
      // A session whose reply was not used is not continued.
      if (_closed || toolsNotOffered || removed != null) {
        await kept.end();
      } else {
        _keepSession(_Kept(kept, key, _clock()));
      }
    }
    if (folderLeft != null) {
      final left = 'claude\'s folder ${folderLeft.path} could not be deleted';
      return StoppedPartway(
        why: switch (outcome) {
          StoppedPartway(:final why) => '$why; $left',
          Ran() || NothingRan() => left,
        },
        done: switch (outcome) {
          Ran(:final output) => output,
          NothingRan() || StoppedPartway() => null,
        },
      );
    }
    return outcome;
  }

  /// Why Claude Code removed an image from [result]'s conversation, or null
  /// when it removed none.
  static claude_code.MediaRemovalReason? _imagesRemoved(
    claude_code.RunResult result,
  ) => switch (result) {
    claude_code.Answered(:final mediaRemoved) ||
    claude_code.ToolsProposed(:final mediaRemoved) => mediaRemoved,
    claude_code.Refused() ||
    claude_code.Failed() ||
    claude_code.ApiFailed() ||
    claude_code.DeadlineHit() => null,
  };

  /// [result] as the outcome the logbook keeps. [window] is the context
  /// window remembered for the call's account and model, given to a proposal
  /// of tools, whose run ends before Claude Code says it.
  static Outcome<ModelOutput> _outcomeOf(
    claude_code.RunResult result,
    int? window,
  ) => switch (result) {
    claude_code.Answered(
      :final text,
      :final usage,
      :final stop,
      :final rateLimits,
    ) =>
      Ran(switch (stop) {
        claude_code.AnswerStop.finished => FinishedModelOutput(
          text: _kept(text),
          usage: _usage(usage, null),
          planUsage: _planUsage(rateLimits),
        ),
        claude_code.AnswerStop.cutOff => CutOffModelOutput(
          text: _kept(text),
          usage: _usage(usage, null),
          planUsage: _planUsage(rateLimits),
        ),
      }),
    claude_code.ToolsProposed(
      :final text,
      :final calls,
      :final usage,
      :final rateLimits,
    ) =>
      _proposed(
        _kept(text),
        calls,
        _usage(usage, window),
        _planUsage(rateLimits),
      ),
    claude_code.Refused(:final why) => StoppedPartway(
      why: 'claude: ${_words(why)}',
      done: null,
    ),
    claude_code.Failed(:final why, asked: true) => StoppedPartway(
      why: _kept(why),
      done: null,
    ),
    claude_code.Failed(:final why, asked: false) => NothingRan(_kept(why)),
    claude_code.ApiFailed(:final why) => StoppedPartway(
      why: _kept(why),
      done: null,
    ),
    claude_code.DeadlineHit(:final deadline, :final asked) =>
      asked
          ? StoppedPartway(
              why: 'timed out after ${deadline.inSeconds}s',
              done: null,
            )
          : NothingRan('timed out after ${deadline.inSeconds}s'),
  };

  /// [text] from Claude Code with U+FFFD in place of each lone surrogate or
  /// noncharacter, which an outcome's JSON can't hold. The call has already
  /// happened, so its text is kept rather than refused.
  static String _kept(String text) => replaceNonInterchangeCharacters(text);

  /// The tools the model called, as is_model_vocabulary's calls; a call
  /// that can't be one stops the call, the model having been asked.
  static Outcome<ModelOutput> _proposed(
    String text,
    List<claude_code.ToolCall> calls,
    ModelUsage? usage,
    PlanUsage? planUsage,
  ) {
    final proposed = <ToolCall>[];
    for (final call in calls) {
      final name = _kept(call.name.value);
      final id = ToolCallId.parse(call.id.value);
      final input = ToolInput.parse(jsonEncode(call.input));
      if (id == null || input == null) {
        return StoppedPartway(
          why: 'the model called $name with an unreadable id or input',
          done: null,
        );
      }
      proposed.add(
        ToolCall(id: id, name: CalledToolName.fromSent(name), input: input),
      );
    }
    return Ran(
      ProposedToolCalls(
        text: text,
        calls: proposed,
        usage: usage,
        planUsage: planUsage,
      ),
    );
  }

  /// Claude Code's last rate-limit report in the run as the account's plan
  /// usage; null when it sent none, or one with nothing in it.
  static PlanUsage? _planUsage(claude_code.RateLimits? limits) {
    if (limits == null) return null;
    final windows = [
      ?_planWindow(limits.fiveHour, const Duration(hours: 5)),
      ?_planWindow(limits.sevenDay, const Duration(days: 7)),
    ];
    // claude_code_as_model reads a missing status as unknown, so an event with
    // no status and no windows said nothing.
    if (windows.isEmpty &&
        limits.status == claude_code.RateLimitStatus.unknown) {
      return null;
    }
    return PlanUsage.of(status: _planStatus(limits.status), windows: windows);
  }

  /// One of the plan's general windows, [length] long; null when Claude
  /// Code gave no utilisation a [PlanWindow] can hold.
  static PlanWindow? _planWindow(
    claude_code.RateLimitWindow? w,
    Duration length,
  ) => switch (w) {
    claude_code.RateLimitWindow(
      :final status,
      utilisation: final used?,
      :final resetsAt,
    )
        when used >= 0 && used.isFinite =>
      PlanWindow.of(
        length: length,
        used: used,
        resetsAt: resetsAt,
        status: _planStatus(status),
      ),
    _ => null,
  };

  static PlanStatus _planStatus(claude_code.RateLimitStatus status) =>
      switch (status) {
        claude_code.RateLimitStatus.allowed => PlanStatus.allowed,
        claude_code.RateLimitStatus.allowedWarning =>
          PlanStatus.allowedWithWarning,
        claude_code.RateLimitStatus.rejected => PlanStatus.rejected,
        claude_code.RateLimitStatus.unknown => PlanStatus.unknown,
      };

  /// [usage] as is_model_vocabulary's, with [window] when it names none.
  static ModelUsage? _usage(claude_code.RunUsage? usage, int? window) =>
      switch (usage) {
        null => null,
        claude_code.RunUsage(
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
  (claude_code.AnsweredClaude, List<claude_code.TextBlock>)? _continuable(
    _KeepKey key,
    List<claude_code.ClaudeMessage> messages,
  ) {
    final now = _clock();
    for (final session in [..._idle]) {
      final stale = !now.isBefore(session.since.add(_sessionLifetime));
      if (session.claude.hasExited || stale) {
        _idle.remove(session);
        final why = session.claude.hasExited
            ? _KeptEnded.exited
            : _KeptEnded.lifetime;
        _inBackground(
          () => _endKept(session, _KeptAs.session, why),
          'ending a kept claude',
        );
      }
    }
    for (final session in _idle.reversed) {
      final held = session.claude.held;
      if (session.key != key || messages.length != held.length + 1) continue;
      if (!_begins(messages, held)) continue;
      // Only the person's words: a tool result can't follow a whole answer.
      if (messages.last case claude_code.UserMessage(:final blocks)
          when !blocks.every((block) => block is claude_code.TextBlock)) {
        continue;
      }
      final said = switch (messages.last) {
        claude_code.UserMessage(:final blocks) => [
          for (final block in blocks)
            if (block case final claude_code.TextBlock text) text,
        ],
        claude_code.AssistantMessage() => const <claude_code.TextBlock>[],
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
  void _keepSession(_Kept<claude_code.AnsweredClaude> session) {
    _idle.add(session);
    session.expireAfter(_sessionLifetime, () {
      if (_idle.remove(session)) {
        _inBackground(
          () => _endKept(session, _KeptAs.session, _KeptEnded.lifetime),
          'ending a kept claude',
        );
      }
    });
    while (_idle.length > _liveSessions) {
      _inBackground(
        () => _endKept(_idle.removeAt(0), _KeptAs.session, _KeptEnded.tooMany),
        'ending a kept claude',
      );
    }
  }

  /// The waiting spare for [key] if it can still be used, taking it from
  /// the waiting ones; null when there is none to use.
  claude_code.WaitingClaude? _takeSpare(_KeepKey key) {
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
    _inBackground(
      () => _endKept(spare, _KeptAs.spare, why),
      'ending a kept claude',
    );
    return null;
  }

  /// Whether [messages] begins with exactly [held].
  static bool _begins(
    List<claude_code.ClaudeMessage> messages,
    List<claude_code.ClaudeMessage> held,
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
    final (account, setup) = key;
    final claude_code.WaitingClaude claude;
    switch (await claude_code.WaitingClaude.start(setup, _launcher)) {
      case claude_code.Started(claude: final started):
        claude = started;
      case claude_code.NotStarted(:final why) ||
          claude_code.NotStartedFolderLeft(:final why):
        _log('$account ${setup.model}: no spare: $why');
        return;
    }
    final spare = _Kept(claude, key, _clock());
    if (_closed) return spare.end();
    final replaced = _waiting.remove(key);
    _waiting[key] = spare;
    spare.expireAfter(_spareLifetime, () {
      if (_waiting[key] != spare) return;
      _waiting.remove(key);
      _inBackground(
        () => _endKept(spare, _KeptAs.spare, _KeptEnded.lifetime),
        'ending a kept claude',
      );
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

  static String _clip(String s) => _cut(s, 2000);

  /// A refusal is kept for good, so a few words, not a body.
  static String _words(String text) => _cut(text, 200);

  /// [text] as [_kept] keeps it, at most [most] code units and a `…`. Cut
  /// first, since a cut can leave half a surrogate pair.
  static String _cut(String text, int most) =>
      _kept(text.length <= most ? text : '${text.substring(0, most)}…');

  /// Runs [work], which no call waits on, so that whatever it throws is
  /// logged as an ALARM, saying it was [what], rather than ending the
  /// process and every call in it.
  void _inBackground(Future<void> Function() work, String what) => unawaited(
    // Future.sync, so a throw before [work] reaches its first await is
    // caught here too.
    Future.sync(work).then<void>(
      (_) {},
      onError: (Object e) => _log('ALARM: $what failed: ${_clip('$e')}'),
    ),
  );

  /// Ends [kept], which no call has taken, and logs why and how long it
  /// waited.
  Future<void> _endKept(
    _Kept<claude_code.HeldClaude> kept,
    _KeptAs keptAs,
    _KeptEnded why,
  ) {
    final (account, setup) = kept.key;
    final waited = _clock().difference(kept.since);
    final minutes = waited.inMinutes;
    final seconds = waited.inSeconds % 60;
    _log(
      '$account ${setup.model}: ended a kept ${keptAs.name} that waited '
      '$minutes min $seconds s: ${why.reason}',
    );
    return kept.end();
  }
}

/// Which spares and sessions a call can use: they share its account and
/// claude_code_as_model's setup (credential, model, system prompt and tools), all
/// fixed when `claude` starts.
typedef _KeepKey = (Account, claude_code.ClaudeCodeSetup);

/// A `claude` the driver keeps for a later call: a spare or a live
/// session, since when it has waited, and its lifetime's timer.
final class _Kept<C extends claude_code.HeldClaude> {
  _Kept(this.claude, this.key, this.since);

  final C claude;
  final _KeepKey key;
  final DateTime since;

  /// Ends it once it has waited its lifetime: a kept `claude` holds memory
  /// and its account's credential whether or not another call comes.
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

/// Each level Claude Code's `--effort` takes. `ultra` is sent as `max`, the
/// most Claude Code takes; a level missing here is refused.
final _claudeCodeEfforts = {
  Effort.low: claude_code.ClaudeCodeEffort.low,
  Effort.medium: claude_code.ClaudeCodeEffort.medium,
  Effort.high: claude_code.ClaudeCodeEffort.high,
  Effort.xhigh: claude_code.ClaudeCodeEffort.xhigh,
  Effort.max: claude_code.ClaudeCodeEffort.max,
  Effort.ultra: claude_code.ClaudeCodeEffort.max,
};

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:is_action_vocabulary/is_action_vocabulary.dart';
import 'package:is_agent_loop_entries/is_agent_loop_entries.dart';
import 'package:is_claude_code_driver/is_claude_code_driver.dart';
import 'package:is_content_id/is_content_id.dart';
import 'package:is_driver_unit_take_loop/is_driver_unit_take_loop.dart';
import 'package:is_driver_version_check/is_driver_version_check.dart';
import 'package:is_flight_director_entries/is_flight_director_entries.dart';
import 'package:is_logbook_service/is_logbook_service.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show
        AllowHead,
        DecisionBody,
        DriverName,
        Kind,
        SenderWritableKind,
        TakeBody,
        TakeNonce,
        UserId;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';
import 'package:test/test.dart';

import 'decisions_for_tests.dart';
import 'fake_claude.dart';

/// This test's own process, which lives as long as the logbook it runs.
final class _ThisProcess implements DriverProcess {
  const _ThisProcess();

  @override
  ProcessLife life() => Alive(pid);

  @override
  void close() {}
}

/// The driver against a real logbook service: the loop's trajectory, its
/// model request in pieces, the flight director's allow, then the driver's serving
/// entry, take and outcome, each written and read over the sockets.
void main() {
  final userName = '${Process.runSync('id', ['-un']).stdout}'.trim();
  final trajectory = 'a1' * 32;
  final run = UnitRun.parse('0123456789abcdef0123456789abcdef')!;

  // Where systemd runs the driver, which neither CI nor a Mac does.
  final version = DriverVersion.parse(
    '0::/system.slice/system-version_${'a' * 40}_${'b' * 12}.slice/'
    'intersyntactic-claude-code-driver.service',
  )!;

  // The driver that shows live text, played by the test.
  final xflowDriver = DriverName.parse('xflow-driver')!;
  final xflowUser = UserId.parse(me.number + 1)!;
  final xflowVersion = DriverVersion.parse(
    '0::/system.slice/system-version_${'a' * 40}_${'b' * 12}.slice/'
    'intersyntactic-xflow-driver.service',
  )!;

  late Directory dir;
  late FakeClaude fake;
  late LogbookService service;
  late LogbookWriter writer;
  late LogbookReader reader;

  /// The logbook service on [dir]. It reads from the kernel which user a
  /// connection is, unless [connecting] says so in the kernel's place.
  Future<LogbookService> startLogbook({UserId Function()? connecting}) {
    return LogbookService.start(
      Directory('${dir.path}/j')..createSync(),
      SenderTable.parse(
        utf8.encode(
          '$userName users-assigned-to-trajectory model-request '
          'model-request-piece action-proposed-by-agent-loop '
          'flight-director-decision-on-action take outcome-of-proposed-action '
          'driver-process-serving driver-version-expected\n'
          '${xflowUser.number} take\n'
          'reads: $userName *\n'
          'driver: claude-code-driver '
          '$userName=intersyntactic-claude-code-driver.service\n'
          'driver: xflow-driver '
          '${xflowUser.number}=intersyntactic-xflow-driver.service\n',
        ),
      ),
      File('${dir.path}/w.sock'),
      readSocket: File('${dir.path}/r.sock'),
      socketUserReader: connecting == null
          ? null
          : SocketUserReader(
              kernel: Kernel.linux,
              readOption: (_, _) => Uint8List(12)
                ..buffer.asByteData().setUint32(
                  4,
                  connecting().number,
                  Endian.host,
                ),
              overflowUid: () => 65534,
            ),
      readDriverProcess: (_) => DriverProcessRead.of(
        const _ThisProcess(),
        connecting?.call() == xflowUser ? xflowVersion : version,
      )!,
    );
  }

  setUp(() async {
    // Unix socket paths are short (about 104 bytes on macOS).
    dir = Directory('/tmp').createTempSync('ccl');
    fake = await FakeClaude.create();
    service = await startLogbook();
    writer = LogbookWriter('${dir.path}/w.sock');
    reader = LogbookReader('${dir.path}/r.sock');
    // As a deploy writes it: a take from any other version is refused.
    for (final (driver, version) in [
      (claudeCodeDriver.name, version),
      (xflowDriver, xflowVersion),
    ]) {
      final expected = await writer.write(
        Kind.driverVersionExpected,
        DriverVersionExpectedBody(driver, version).encode(),
        previous: null,
      );
      expect(expected, isA<Written>());
    }
  });

  tearDown(() async {
    await service.close();
    await fake.delete();
    dir.deleteSync(recursive: true);
  });

  Future<ObjectId> write(
    SenderWritableKind kind,
    List<int> body, {
    ObjectId? after,
  }) async {
    final result = await writer.write(kind, body, previous: after);
    return switch (result) {
      Written(:final entry) => entry,
      WriteRefused(:final why) => throw StateError('$kind: refused $why'),
      final other => throw StateError('$kind: $other'),
    };
  }

  /// The first [count] entries of [kind] in the logbook, waiting for them if
  /// need be.
  Future<List<Entry>> firstOf(Kind kind, {int count = 1}) async {
    final found = <Entry>[];
    await for (final item in reader.subscribe(kinds: {kind})) {
      if (item case final Entry entry) found.add(entry);
      if (found.length == count) return found;
    }
    throw StateError('the subscription to $kind ended');
  }

  /// The loop's trajectory, whose chain each call's entries extend.
  Future<ObjectId> startTrajectory() => write(
    Kind.parse('users-assigned-to-trajectory')!,
    utf8.encode(
      '{"trajectory":"$trajectory","mission":"${'b1' * 32}",'
      '"loopUser":"${me.number}","suit":"5004"}',
    ),
  );

  /// Writes a call saying [said] after [tip], as a loop writes it: its model
  /// request in pieces, then its proposal. Then the flight director's allow
  /// of it, its text let out live when [streams] says so. The proposal is the
  /// chain's new tip.
  Future<ObjectId> allowedCall(
    String said, {
    required ObjectId after,
    bool streams = false,
  }) async {
    var tip = after;
    final written = <Uint8List>[];
    Future<ObjectId> extend(SenderWritableKind kind, String body) async {
      written.add(utf8.encode('$kind\n${tip.hex}\n$body'));
      return tip = await write(kind, utf8.encode(body), after: tip);
    }

    Future<TextFromPieces> text(String t) async {
      final piece = await extend(
        ModelRequestPiece.kind,
        jsonEncode(ModelRequestPiece.of(t)!.toJson()),
      );
      return TextFromPieces.of(
        pieces: [EntryId.parse(piece.hex)!],
        sha256: ObjectId.of(utf8.encode(t)),
      )!;
    }

    final systemPrompt = await text('You are Cam.');
    final request = await text(
      ModelRequest(tools: const [], items: [UserSaid(said)]).encode(),
    );
    final requestEntry = await extend(
      ModelRequestFromPieces.kind,
      jsonEncode(
        ModelRequestFromPieces(
          systemPrompt: systemPrompt,
          request: request,
        ).toJson(),
      ),
    );
    final allow = decidedModelCall(
      EntryId.parse(requestEntry.hex)!,
      trajectory: TrajectoryId.parse(trajectory)!,
      entries: [...written],
      granted: CallGoesAsStartingModel(
        ModelAndAccount(account: teamAccount, model: haiku),
        rules: EntryId.parse('c1' * 32)!,
      ),
      previous: requestEntry,
      streams: streams,
    );
    final proposal = await extend(
      ActionProposedByAgentLoop.kind,
      proposalBody(
        AskTheModelAction(
          ModelRequestEntryId(request: EntryId.parse(requestEntry.hex)!),
        ),
      ),
    );
    expect(allow.proposed, EntryId.parse(proposal.hex));
    await write(FlightDirectorDecisionOnAction.kind, allow.body);
    return proposal;
  }

  test('takes an allowed model call, asks Claude Code, and records the reply '
      'after its take', () async {
    final proposal = await allowedCall('Hi', after: await startTrajectory());
    final driver = await fake.start(
      fake.script([init([]), delta('Hello'), result('Hello from the account')]),
    );
    addTearDown(driver.close);
    final logged = <String>[];
    final takeLoop = takeLoopOfAllowedModelCalls(
      entries: ModelCallTakeEntries(run, me, logged.add),
      subscribe: reader.subscribe,
      write: writer.write,
      passLiveText: writer.passLiveText,
      get: reader.get,
      driver: driver,
      log: logged.add,
      onProblem: (p) => fail('$p'),
    );
    final running = takeLoop.run();

    // The outcome, as the loop would find it.
    final [outcome] = await firstOf(Kind.outcomeOfProposedAction)
        .timeout(const Duration(seconds: 10));
    await takeLoop.close();
    await running;

    final read = readOutcomeOfProposedAction(utf8.decode(outcome.body))!;
    expect(read.proposed, EntryId.parse(proposal.hex));
    expect(jsonEncode(read.result), contains('Hello from the account'));
    expect(fake.sentTurns, ['Hi']);
    expect(
      fake.systemPrompt,
      'You are Cam.\n\n${ClaudeCodeDriver.aboutClaudeCode}',
    );

    // Its previous is this driver's take, which extends the decision.
    final take = (await reader.get(outcome.previous!)) as GotEntry;
    expect(take.entry.kind, Kind.take);
    expect(
      ModelCallTakeEntries(run, me, (_) {}).readTake(take.entry)!.byThisUnit,
      isTrue,
    );

    // The driver's serving entry came first, naming this run.
    final [serving] = await firstOf(Kind.driverProcessServing)
        .timeout(const Duration(seconds: 5));
    expect(
      DriverProcessServing.fromEntryBody(serving.body),
      isA<OtherDriverProcessServing>()
          .having((s) => s.run, 'run', run)
          .having((s) => s.streamsModelText, 'streamsModelText', isTrue),
    );
    expect(logged, isEmpty);
  });

  group('live text', () {
    late UserId connecting;

    setUp(() async {
      await service.close();
      connecting = me;
      service = await startLogbook(connecting: () => connecting);
    });

    /// What the driver that shows it hears of a call whose allow lets its
    /// text out live when [streams] says so, while Claude Code prints
    /// [lines], and the call's outcome. The empty text a run starts with is left out: whether it is
    /// heard depends on which side is quicker.
    Future<(List<String>, Entry)> heardOf(
      List<String> lines, {
      bool streams = false,
    }) async {
      await allowedCall('Hi', after: await startTrajectory(), streams: streams);
      final [call] = await firstOf(FlightDirectorDecisionOnAction.kind);
      final permission = await write(
        FlightDirectorDecisionOnAction.kind,
        DecisionBody(
          call.id,
          AllowHead(
            xflowDriver,
            DateTime.utc(2099),
            reads: const {},
            liveText: true,
          ),
          utf8.encode('where it goes'),
        ).encode(),
      );
      connecting = xflowUser;
      await write(
        Kind.take,
        TakeBody(xflowUser, TakeNonce.generate()).encode(),
        after: permission,
      );
      final heard = <String>[];
      final listening = Completer<void>();
      final ended = reader.listenForLiveText(permission).forEach((item) {
        switch (item) {
          case ListeningForLiveText():
            listening.complete();
          case LiveTextArrived(:final text):
            if (heard.isNotEmpty || text.text.isNotEmpty) heard.add(text.text);
          case LiveTextEnded():
            heard.add('ended');
        }
      });
      await listening.future;
      connecting = me;

      final driver = await fake.start(
        fake.script(lines, pause: const Duration(milliseconds: 600)),
      );
      addTearDown(driver.close);
      final takeLoop = takeLoopOfAllowedModelCalls(
        entries: ModelCallTakeEntries(run, me, fail),
        subscribe: reader.subscribe,
        write: writer.write,
        passLiveText: writer.passLiveText,
        get: reader.get,
        driver: driver,
        log: fail,
        onProblem: (p) => fail('$p'),
      );
      final running = takeLoop.run();
      final [outcome] = await firstOf(Kind.outcomeOfProposedAction)
          .timeout(const Duration(seconds: 15));
      await ended.timeout(const Duration(seconds: 5));
      await takeLoop.close();
      await running;
      return (heard, outcome);
    }

    test('is the answer so far, ends with the outcome, and is in no other '
        'entry', () async {
      final (heard, outcome) = await heardOf([
        init([]),
        for (final part in ['One', ' two', ' three']) delta(part),
        result('One two three'),
      ], streams: true);
      expect(heard.last, 'ended');
      final texts = heard.sublist(0, heard.length - 1);
      expect(texts, hasLength(greaterThan(1)));
      for (final text in texts) {
        expect('One two three', startsWith(text));
        expect(text, isNotEmpty);
      }
      final holdingText = <ObjectId>[];
      await for (final item in reader.subscribe()) {
        if (item is CaughtUp) break;
        if (item case final Entry entry
            when utf8.decode(entry.body).contains('One')) {
          holdingText.add(entry.id);
        }
      }
      expect(holdingText, [outcome.id]);
    });

    test('of a call that fails is taken back before its outcome', () async {
      final (heard, _) = await heardOf([
        init([]),
        delta('One'),
        delta(' two'),
        result('overloaded', error: true),
      ], streams: true);
      expect(heard.first, startsWith('One'));
      expect(heard.sublist(heard.length - 2), ['', 'ended']);
    });

    test('is not sent when the allow does not say so', () async {
      final (heard, _) = await heardOf([init([]), delta('One'), result('One')]);
      expect(heard, ['ended']);
    });
  });

  group('text from Claude Code that JSON can\'t carry', () {
    // U+FDD0 raw, U+FDD0 as an escape, and a lone surrogate, which can only
    // arrive as an escape.
    String withBadText(String line) =>
        line.replaceAll('BAD', '\u{FDD0}${r'\u'}fdd0${r'\u'}dead');
    const replaced = '\u{FFFD}\u{FFFD}\u{FFFD}';

    for (final (name, lines, recorded) in [
      ('an answer', [delta('a BAD b'), result('a BAD b')], 'a $replaced b'),
      ('a refusal', [result('no BAD', error: true)], 'no $replaced'),
    ]) {
      test('in $name still records its outcome, and the same process answers '
          'the next call', () async {
        final driver = await fake.start(
          fake.script([init([]), for (final line in lines) withBadText(line)]),
        );
        addTearDown(driver.close);
        final takeLoop = takeLoopOfAllowedModelCalls(
          entries: ModelCallTakeEntries(run, me, fail),
          subscribe: reader.subscribe,
          write: writer.write,
          passLiveText: writer.passLiveText,
          get: reader.get,
          driver: driver,
          log: fail,
          onProblem: (p) => fail('$p'),
        );
        final running = takeLoop.run();

        final first = await allowedCall('Hi', after: await startTrajectory());
        await firstOf(Kind.outcomeOfProposedAction)
            .timeout(const Duration(seconds: 10));
        final second = await allowedCall('Still there?', after: first);
        final outcomes = [
          for (final entry in await firstOf(
            Kind.outcomeOfProposedAction,
            count: 2,
          ).timeout(const Duration(seconds: 10)))
            readOutcomeOfProposedAction(utf8.decode(entry.body))!,
        ];
        await takeLoop.close();
        await running;

        expect(
          [for (final outcome in outcomes) outcome.proposed.hex],
          [first.hex, second.hex],
        );
        for (final outcome in outcomes) {
          expect(jsonEncode(outcome.result), contains(recorded));
        }
      });
    }

    test('in an outcome the driver let through is recorded as a fixed one, '
        'and the loop goes on', () async {
      final problems = <TakeLoopProblem>[];
      final takeLoop = DriverUnitTakeLoop<ModelCallToTake, ModelOutput>(
        entries: ModelCallTakeEntries(run, me, fail),
        subscribe: reader.subscribe,
        write: writer.write,
        perform: (_) async =>
            const Ran(FinishedModelOutput(text: '\u{FDD0}', usage: null)),
        onProblem: problems.add,
      );
      final running = takeLoop.run();

      final first = await allowedCall('Hi', after: await startTrajectory());
      final second = await allowedCall('Again', after: first);
      final outcomes = await firstOf(
        Kind.outcomeOfProposedAction,
        count: 2,
      ).timeout(const Duration(seconds: 10));
      await takeLoop.close();
      await running;

      expect(
        {
          for (final entry in outcomes)
            readOutcomeOfProposedAction(utf8.decode(entry.body))!.proposed.hex,
        },
        {first.hex, second.hex},
      );
      expect(problems, [isA<OutcomeUnencodable>(), isA<OutcomeUnencodable>()]);
    });
  });
}

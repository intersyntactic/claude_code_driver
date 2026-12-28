import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:is_action_vocabulary/is_action_vocabulary.dart';
import 'package:is_agent_loop_entries/is_agent_loop_entries.dart';
import 'package:is_claude_code_driver/is_claude_code_driver.dart';
import 'package:is_content_id/is_content_id.dart';
import 'package:is_driver_unit_take_loop/is_driver_unit_take_loop.dart';
import 'package:is_driver_vocabulary/is_driver_vocabulary.dart';
import 'package:is_flight_director_entries/is_flight_director_entries.dart';
import 'package:is_flight_rules/is_flight_rules.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show Kind, LiveTextPassed, NobodyListening, TakeBody, TakeNonce, UserId;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:test/test.dart';

import 'decisions_for_tests.dart';
import 'fake_claude.dart';

ObjectId objectOf(String seed) => ObjectId.of(utf8.encode(seed));
EntryId entryIdOf(String seed) => EntryId.parse(objectOf(seed).hex)!;
TrajectoryId trajectoryOf(String seed) =>
    TrajectoryId.parse(objectOf(seed).hex)!;

/// An entry as the logbook hands it over: header, then [body].
Entry entryOf(
  Kind kind,
  List<int> body, {
  TrajectoryId? trajectory,
  ObjectId? previous,
}) {
  final recorded = Uint8List.fromList([
    ...utf8.encode('$kind\n${previous?.hex ?? '-'}\n'),
    ...body,
  ]);
  return Entry(
    id: ObjectId.of(recorded),
    kind: kind,
    previous: previous,
    trajectory: trajectory,
    recorded: recorded,
  );
}

final trajectory = trajectoryOf('trajectory');
final rules = entryIdOf('rules');
final run = UnitRun.parse('0123456789abcdef0123456789abcdef')!;
final user = UserId.parse(1001)!;
final someoneElse = UserId.parse(1002)!;

final startingModel = CallGoesAsStartingModel(
  ModelAndAccount(account: teamAccount, model: haiku),
  rules: rules,
);

/// The decision [body] as an entry on [trajectory]'s chain, or [on]'s, or
/// on none.
Entry decisionEntry(Uint8List body, {TrajectoryId? on, bool onAChain = true}) =>
    entryOf(
      Kind.flightDirectorDecisionOnAction,
      body,
      trajectory: onAChain ? (on ?? trajectory) : null,
    );

/// A model request as the loop writes it: its entry, and the entry of the one
/// piece that is each of its texts.
typedef RequestEntries = ({Entry request, List<Entry> pieces});

/// A request of [systemPrompt] and [request] on [trajectory]'s chain.
RequestEntries requestEntriesOf(String systemPrompt, String request) {
  Entry piece(String text) => entryOf(
    ModelRequestPiece.kind,
    utf8.encode(jsonEncode(ModelRequestPiece.of(text)!.toJson())),
    trajectory: trajectory,
    previous: objectOf('before $text'),
  );
  final pieces = [piece(systemPrompt), piece(request)];
  final [forSystemPrompt, forRequest] = [
    for (final (i, text) in [systemPrompt, request].indexed)
      TextFromPieces.of(
        pieces: [pieces[i].entryId],
        sha256: ObjectId.of(utf8.encode(text)),
      )!,
  ];
  return (
    request: entryOf(
      ModelRequestFromPieces.kind,
      utf8.encode(
        jsonEncode(
          ModelRequestFromPieces(
            systemPrompt: forSystemPrompt,
            request: forRequest,
          ).toJson(),
        ),
      ),
      trajectory: trajectory,
      previous: objectOf('tip'),
    ),
    pieces: pieces,
  );
}

/// A request the flight director allows, its texts as named.
final wellFormed = requestEntriesOf('You are Cam.', 'Hi');

/// The call of [of] allowed as [granted] to [to].
({Uint8List body, EntryId proposed}) allowToCall({
  ModelDriver? to,
  RequestEntries? of,
  CallSettingsGranted? granted,
}) => decidedModelCall(
  (of ?? wellFormed).request.entryId,
  entries: [
    (of ?? wellFormed).request.recorded,
    for (final piece in (of ?? wellFormed).pieces) piece.recorded,
  ],
  trajectory: trajectory,
  granted: granted ?? startingModel,
  modelDriver: to,
);

void main() {
  late List<String> logged;
  late ModelCallTakeEntries entries;

  setUp(() {
    logged = [];
    entries = ModelCallTakeEntries(run, user, logged.add);
  });

  group('an allow is read as a model call', () {
    test('when it is a model call to this driver, on a trajectory', () {
      final allow = allowToCall();
      final call = entries.allowed(decisionEntry(allow.body))!;
      expect(call.trajectory, trajectory);
      expect(call.proposed, allow.proposed);
      expect(call.request, wellFormed.request.entryId);
      expect(call.granted.settings.account, teamAccount);
      expect(call.granted.settings.model, haiku);
      expect(call.granted.effort, isNull);
      expect(logged, isEmpty);
    });

    test('its trajectory is the logbook\'s, not the body\'s', () {
      final elsewhere = trajectoryOf('elsewhere');
      final call = entries.allowed(
        decisionEntry(allowToCall().body, on: elsewhere),
      )!;
      expect(call.trajectory, elsewhere);
    });

    test('never when it is another model driver\'s, a file driver\'s, a deny, '
        'or another kind, and nothing is logged for those', () {
      expect(
        entries.allowed(decisionEntry(allowToCall(to: chatGptDriver).body)),
        isNull,
      );
      expect(
        entries.allowed(
          decisionEntry(
            decided(
              ReadAction(RelativePath.parse('notes.txt')!),
              trajectory: trajectory,
            ).body,
          ),
        ),
        isNull,
      );
      expect(
        entries.allowed(
          decisionEntry(
            decidedModelCall(
              wellFormed.request.entryId,
              trajectory: trajectory,
              refused: const RefusedByRules('no'),
            ).body,
          ),
        ),
        isNull,
      );
      expect(entries.allowed(entryOf(Kind.take, utf8.encode('x'))), isNull);
      expect(logged, isEmpty);
    });

    test('an unreadable decision, or an allow to this driver off any chain, '
        'is logged', () {
      expect(
        entries.allowed(decisionEntry(utf8.encode('not a decision'))),
        isNull,
      );
      expect(
        entries.allowed(decisionEntry(allowToCall().body, onAChain: false)),
        isNull,
      );
      expect(logged, hasLength(2));
      expect(logged.first, contains('unreadable'));
      expect(logged.last, contains('not a model call on a trajectory'));
    });
  });

  test('a take names this user and nonce, and reads back as this unit\'s', () {
    final nonce = TakeNonce.generate();
    final take = entries.take(nonce);
    expect(take.kind, Kind.take);
    expect(TakeBody.parse(take.body), TakeBody(user, nonce));
    final read = entries.readTake(entryOf(take.kind, take.body))!;
    expect(read.byThisUnit, isTrue);
    expect(read.nonce, nonce);
    final theirs = TakeBody(someoneElse, nonce).encode();
    expect(entries.readTake(entryOf(Kind.take, theirs))!.byThisUnit, isFalse);
    expect(entries.readTake(entryOf(Kind.take, utf8.encode('junk'))), isNull);
  });

  test('serving names this driver and run, as the take loop reads it', () {
    final serving = entries.serving;
    expect(serving.kind, Kind.driverProcessServing);
    final read = DriverProcessServing.fromEntryBody(serving.body);
    expect(read.driver, claudeCodeDriver.name);
    expect(read.run, run);
  });

  test('the outcome is the body outcomes have, naming the proposal', () {
    final allow = allowToCall();
    final call = entries.allowed(decisionEntry(allow.body))!;
    const outcome = Ran<ModelOutput>(
      FinishedModelOutput(text: 'Hi', usage: null),
    );
    final written = entries.outcome(call, outcome);
    expect(written.kind, Kind.outcomeOfProposedAction);
    expect(
      utf8.decode(written.body),
      jsonEncode(
        outcomeOfProposedActionToJson(
          allow.proposed,
          outcome.toJson((r) => r.toJson()),
        ),
      ),
    );
    final read = readOutcomeOfProposedAction(utf8.decode(written.body))!;
    expect(read.proposed, allow.proposed);
  });

  test('every model call is one a later driver process asks again', () {
    final call = entries.allowed(decisionEntry(allowToCall().body))!;
    expect(entries.onlyReads(call), isTrue);
  });

  group('the texts', () {
    late Map<ObjectId, Got> logbook;
    late ModelCallToTake call;

    Future<Got> get(ObjectId id) async => logbook[id] ?? const GotNone();

    /// Writes each of [pieces] as a piece entry on [on] and returns the
    /// text that names them.
    TextFromPieces textOf(List<String> pieces, {TrajectoryId? on}) {
      final ids = <EntryId>[];
      for (final p in pieces) {
        final e = entryOf(
          ModelRequestPiece.kind,
          utf8.encode(jsonEncode(ModelRequestPiece.of(p)!.toJson())),
          trajectory: on ?? trajectory,
          previous: objectOf('${ids.length}$p'),
        );
        logbook[e.id] = GotEntry(e);
        ids.add(e.entryId);
      }
      return TextFromPieces.of(
        pieces: ids,
        sha256: ObjectId.of(utf8.encode(pieces.join())),
      )!;
    }

    /// Puts a request entry naming [systemPrompt] and [request] where the
    /// allowed call's is. The flight director allows only a request whose
    /// pieces it read and checked, so a broken one can only be a logbook
    /// answering this driver differently, which is what the driver's own
    /// check is for.
    void requestFor(TextFromPieces systemPrompt, TextFromPieces request) {
      final e = entryOf(
        ModelRequestFromPieces.kind,
        utf8.encode(
          jsonEncode(
            ModelRequestFromPieces(
              systemPrompt: systemPrompt,
              request: request,
            ).toJson(),
          ),
        ),
        trajectory: trajectory,
        previous: objectOf('tip'),
      );
      logbook[wellFormed.request.id] = GotEntry(e);
      call = entries.allowed(decisionEntry(allowToCall().body))!;
    }

    setUp(() => logbook = {});

    test('are each piece joined in order', () async {
      final items = ModelRequest(
        tools: const [],
        items: const [UserSaid('Hi')],
      ).encode();
      final cut = items.length ~/ 2;
      requestFor(
        textOf(['You are ', 'Cam.']),
        textOf([items.substring(0, cut), items.substring(cut)]),
      );
      final read = await readModelRequestTexts(call, get);
      final output =
          (read as Ran<({String systemPrompt, ModelRequest request})>).output;
      expect(output.systemPrompt, 'You are Cam.');
      expect(output.request.encode(), items);
    });

    test('refuse anything but a {tools, items} request', () async {
      for (final request in [
        '[{"role":"user","content":"hi"}]',
        'User: hi',
        '{"tools":[],"items":[],"n":9007199254740993}',
      ]) {
        requestFor(textOf(['You are Cam.']), textOf([request]));
        final read = await readModelRequestTexts(call, get);
        expect(
          (read as NothingRan).why,
          contains('not a {tools, items} request'),
          reason: request,
        );
      }
    });

    test('refuse a piece on another trajectory\'s chain', () async {
      requestFor(
        textOf(['You are Cam.']),
        textOf(['secret'], on: trajectoryOf('another')),
      );
      final read = await readModelRequestTexts(call, get);
      expect(
        (read as NothingRan).why,
        contains('not on the call\'s trajectory'),
      );
    });

    test('refuse pieces that don\'t join to the hash', () async {
      final real = textOf(['Hi']);
      requestFor(
        textOf(['You are Cam.']),
        TextFromPieces.of(pieces: real.pieces, sha256: objectOf('other'))!,
      );
      final read = await readModelRequestTexts(call, get);
      expect((read as NothingRan).why, contains('do not join'));
    });

    test('refuse an entry of the wrong kind, or one that is missing', () async {
      final take = entryOf(Kind.take, utf8.encode('x'), trajectory: trajectory);
      logbook[take.id] = GotEntry(take);
      requestFor(
        textOf(['You are Cam.']),
        TextFromPieces.of(pieces: [take.entryId], sha256: objectOf('x'))!,
      );
      expect(
        ((await readModelRequestTexts(call, get)) as NothingRan).why,
        contains('not a model-request-piece'),
      );
      requestFor(
        textOf(['You are Cam.']),
        TextFromPieces.of(
          pieces: [entryIdOf('nowhere')],
          sha256: objectOf('x'),
        )!,
      );
      expect(
        ((await readModelRequestTexts(call, get)) as NothingRan).why,
        contains('no entry'),
      );
    });

    test('refuse a piece in no chain, unreadable, or that the service '
        'failed to read', () async {
      final cases = {
        'in no chain': GotEntryWithoutHeader(
          objectOf('headless'),
          Uint8List(0),
        ),
        'is corrupt': const GotUnreadable(Unreadable.corrupt),
        'disk on fire': const GotFailed('disk on fire'),
      };
      for (final MapEntry(key: why, value: got) in cases.entries) {
        final id = entryIdOf(why);
        logbook[ObjectId.parse(id.hex)!] = got;
        requestFor(
          textOf(['You are Cam.']),
          TextFromPieces.of(pieces: [id], sha256: objectOf('x'))!,
        );
        expect(
          ((await readModelRequestTexts(call, get)) as NothingRan).why,
          allOf(contains(id.hex), contains(why)),
          reason: why,
        );
      }
    });

    test('a refused read is nothing run, not a crash', () async {
      requestFor(textOf(['You are Cam.']), textOf(['Hi']));
      final read = await readModelRequestTexts(
        call,
        (_) async => throw const ReadRefused('not yours'),
      );
      expect((read as NothingRan).why, contains('not yours'));
    });
  });

  group('a read', () {
    final id = objectOf('any');
    final waits = <Duration>[];
    Future<void> noWait(Duration d) async => waits.add(d);
    setUp(waits.clear);

    test('is asked again after a brief failure, until it answers', () async {
      var calls = 0;
      final got = await retryingBriefFailures((_) async {
        calls++;
        if (calls == 1) throw const ReadUnreachable('socket: gone');
        if (calls == 2) return const GotFailed('busy');
        return const GotNone();
      }, wait: noWait)(id);
      expect(got, isA<GotNone>());
      expect(calls, 3);
      expect(waits, [const Duration(seconds: 1), const Duration(seconds: 2)]);
    });

    test('gives the last answer after its attempts', () async {
      var calls = 0;
      final got = await retryingBriefFailures((_) async {
        calls++;
        return const GotFailed('busy');
      }, wait: noWait)(id);
      expect(got, isA<GotFailed>());
      expect(calls, 4);
      await expectLater(
        retryingBriefFailures(
          (_) async => throw const ReadUnreachable('gone'),
          wait: noWait,
        )(id),
        throwsA(isA<ReadUnreachable>()),
      );
    });

    test('is not asked again when refused or missing', () async {
      var calls = 0;
      await expectLater(
        retryingBriefFailures((_) async {
          calls++;
          throw const ReadRefused('not yours');
        }, wait: noWait)(id),
        throwsA(isA<ReadRefused>()),
      );
      expect(
        await retryingBriefFailures((_) async {
          calls++;
          return const GotNone();
        }, wait: noWait)(id),
        isA<GotNone>(),
      );
      expect(calls, 2);
      expect(waits, isEmpty);
    });
  });

  group('asking as allowed', () {
    late FakeClaude fake;

    setUp(() async => fake = await FakeClaude.create());
    tearDown(() => fake.delete());

    /// A logbook holding one request of [request], allowed as [granted].
    (ModelCallToTake, Future<Got> Function(ObjectId)) allowedRequest(
      String request,
      CallSettingsGranted granted,
    ) {
      final written = requestEntriesOf('You are Cam.', request);
      final logbook = <ObjectId, Got>{
        for (final entry in [written.request, ...written.pieces])
          entry.id: GotEntry(entry),
      };
      final call = ModelCallTakeEntries(run, user, (_) {}).allowed(
        decisionEntry(allowToCall(of: written, granted: granted).body),
      )!;
      return (call, (id) async => logbook[id] ?? const GotNone());
    }

    final hi = ModelRequest(
      tools: const [],
      items: const [UserSaid('Hi')],
    ).encode();

    test('asks the granted account and model, with the texts read', () async {
      final driver = await fake.start(
        fake.script([init([]), delta('Hello'), result('Hello')]),
      );
      addTearDown(driver.close);
      final (call, get) = allowedRequest(hi, startingModel);
      final outcome = await askAsAllowed(call, get: get, driver: driver);
      expect((outcome as Ran<ModelOutput>).output.text, 'Hello');
      expect(fake.sentTurns, ['Hi']);
      expect(
        fake.systemPrompt,
        'You are Cam.\n\n${ClaudeCodeDriver.aboutClaudeCode}',
      );
      expect(fake.noted('args'), isNot(contains('--effort')));
    });

    CallGoesAsChoice chosenAt(Effort effort) => CallGoesAsChoice.of(
      FlightDirectorAllowedCallSettingsChoice(
        trajectoryId: trajectory,
        choice: entryIdOf('choice'),
        chooser: ActorId.parse('slack:U1')!,
        person: PersonName.parse('nick')!,
        row: RuleName.parse('models')!,
        rules: rules,
        settings: ModelAndAccount(account: teamAccount, model: haiku),
        effortChosen: effort,
      ),
      decision: entryIdOf('allowed choice'),
      rules: rules,
    );

    for (final (granted, sent) in [
      (Effort.xhigh, 'xhigh'),
      (Effort.ultra, 'max'),
    ]) {
      test('asks a granted $granted effort as --effort $sent', () async {
        final driver = await fake.start(
          fake.script([init([]), delta('Hello'), result('Hello')]),
        );
        addTearDown(driver.close);
        final (call, get) = allowedRequest(hi, chosenAt(granted));
        final outcome = await askAsAllowed(call, get: get, driver: driver);
        expect((outcome as Ran<ModelOutput>).output.text, 'Hello');
        final args = fake.noted('args').split('\x00');
        expect(args[args.indexOf('--effort') + 1], sent);
      });
    }

    group('live text', () {
      Future<(Outcome<ModelOutput>, List<String>)> asked(
        List<String> lines, {
        bool readable = true,
      }) async {
        final driver = await fake.start(
          fake.script(lines, pause: const Duration(milliseconds: 100)),
        );
        addTearDown(driver.close);
        final (call, get) = allowedRequest(hi, startingModel);
        final sent = <String>[];
        final outcome = await askAsAllowed(
          call,
          get: readable ? get : (_) async => const GotNone(),
          driver: driver,
          liveText: LiveTextSender(
            decision: call.decision,
            pass: (allow, text) async {
              expect(allow.hex, call.decision.hex);
              sent.add(text.text);
              return const LiveTextAnswered(LiveTextPassed());
            },
            log: fail,
            wait: (time) => time == LiveTextSender.withdrawalLimit
                ? Completer<void>().future
                : Future.value(),
          ),
        );
        return (outcome, sent);
      }

      test('takes back an earlier process\'s text even when the request can '
          'no longer be read', () async {
        final (outcome, sent) = await asked([
          init([]),
          result('never'),
        ], readable: false);
        expect(outcome, isA<NothingRan>());
        expect(sent, ['']);
      });

      test('of a call that fails is taken back before its outcome', () async {
        final (outcome, sent) = await asked([
          init([]),
          delta('Hel'),
          result('overloaded', error: true),
        ]);
        expect(outcome, isA<StoppedPartway>());
        expect(sent, ['', 'Hel', '']);
      });

      test('is sent no more once the call has answered, though nobody '
          'listened', () async {
        final driver = await fake.start(
          fake.script([init([]), delta('Hello'), result('Hello')]),
        );
        addTearDown(driver.close);
        final (call, get) = allowedRequest(hi, startingModel);
        var sent = 0;
        final outcome = await askAsAllowed(
          call,
          get: get,
          driver: driver,
          liveText: LiveTextSender(
            decision: call.decision,
            pass: (_, _) async {
              sent++;
              return const LiveTextAnswered(NobodyListening());
            },
            log: fail,
            wait: (_) => Future.delayed(const Duration(milliseconds: 5)),
          ),
        );
        expect(outcome, isA<Ran<ModelOutput>>());
        final sentByTheAnswer = sent;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(sentByTheAnswer, greaterThan(0));
        expect(sent, sentByTheAnswer);
      });

      test('of a call that answers stays', () async {
        final (outcome, sent) = await asked([
          init([]),
          delta('Hello'),
          result('Hello'),
        ]);
        expect(outcome, isA<Ran<ModelOutput>>());
        expect(sent, ['', 'Hello']);
      });
    });

    test('asks nothing at an effort Claude Code does not take', () async {
      final driver = await fake.start(fake.script([init([]), result('never')]));
      addTearDown(driver.close);
      final (call, get) = allowedRequest(
        hi,
        chosenAt(Effort.parse('extreme')!),
      );
      final outcome = await askAsAllowed(call, get: get, driver: driver);
      expect(
        (outcome as NothingRan).why,
        'effort extreme cannot be passed to claude code',
      );
      expect(fake.ran, isFalse);
    });

    test('asks nothing when the texts can\'t be read', () async {
      final driver = await fake.start(fake.script([init([]), result('never')]));
      addTearDown(driver.close);
      final (call, _) = allowedRequest(hi, startingModel);
      final outcome = await askAsAllowed(
        call,
        get: (_) async => const GotNone(),
        driver: driver,
      );
      expect(outcome, isA<NothingRan>());
      expect(fake.ran, isFalse);
    });
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_claude_code_driver/is_claude_code_driver.dart';
import 'package:is_content_id/is_content_id.dart';
import 'package:is_logbook/is_logbook.dart';
import 'package:is_logbook/service.dart';
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_format/is_logbook_format.dart' show Kind;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_shapes/is_shapes.dart';
import 'package:test/test.dart';

import 'decisions_for_tests.dart';
import 'fake_claude.dart';

/// The driver against a real logbook service: the loop's trajectory, its
/// model request in pieces, the airlock's allow, then the driver's serving
/// entry, take and outcome, each written and read over the sockets.
void main() {
  final userName = '${Process.runSync('id', ['-un']).stdout}'.trim();
  final trajectory = 'a1' * 32;
  final run = UnitRun.parse('0123456789abcdef0123456789abcdef')!;

  late Directory dir;
  late FakeClaude fake;
  late LogbookService service;
  late LogbookWriter writer;
  late LogbookReader reader;

  setUp(() async {
    // Unix socket paths are short (about 104 bytes on macOS).
    dir = Directory('/tmp').createTempSync('ccl');
    fake = await FakeClaude.create();
    service = await LogbookService.start(
      Logbook.open(Directory('${dir.path}/j')..createSync())!,
      SenderTable.parse(
        utf8.encode(
          '$userName users-assigned-to-trajectory model-request '
          'model-request-piece action-proposed-by-agent-loop '
          'airlock-decision-on-action take outcome-of-proposed-action '
          'driver-process-serving\n'
          'reads: $userName *\n'
          'driver: claude-code-driver '
          '$userName=intersyntactic-claude-code-driver.service\n',
        ),
      ),
      File('${dir.path}/w.sock'),
      readSocket: File('${dir.path}/r.sock'),
    );
    writer = LogbookWriter('${dir.path}/w.sock');
    reader = LogbookReader('${dir.path}/r.sock');
  });

  tearDown(() async {
    await service.close();
    await fake.delete();
    dir.deleteSync(recursive: true);
  });

  Future<ObjectId> write(String kind, List<int> body, {ObjectId? after}) async {
    final result = await writer.write(Kind.parse(kind)!, body, previous: after);
    return switch (result) {
      Written(:final entry) => entry,
      final other => throw StateError('$kind: $other'),
    };
  }

  /// The first entry of [kind] in the logbook, waiting for one if need be.
  Future<Entry> firstOf(Kind kind) async {
    await for (final item in reader.subscribe(kinds: {kind})) {
      if (item case final Entry entry) return entry;
    }
    throw StateError('the subscription to $kind ended');
  }

  test('takes an allowed model call, asks Claude Code, and records the reply '
      'after its take', () async {
    // The loop's trajectory, its proposal and its model request, in order
    // on one chain.
    var tip = await write(
      'users-assigned-to-trajectory',
      utf8.encode(
        '{"trajectory":"$trajectory","mission":"${'b1' * 32}",'
        '"loopUser":"${me.number}","suit":"5004"}',
      ),
    );
    Future<TextFromPieces> text(String t) async {
      tip = await write(
        ModelRequestPiece.kind,
        utf8.encode(jsonEncode(ModelRequestPiece(t).toJson())),
        after: tip,
      );
      return TextFromPieces(
        pieces: [EntryId.parse(tip.hex)!],
        sha256: ObjectId.of(utf8.encode(t)),
      );
    }

    final systemPrompt = await text('You are Cam.');
    final request = await text(
      ModelRequest(tools: const [], turns: const [UserSaid('Hi')]).encode(),
    );
    final requestEntry = tip = await write(
      ModelRequestFromPieces.kind,
      utf8.encode(
        jsonEncode(
          ModelRequestFromPieces(
            systemPrompt: systemPrompt,
            request: request,
          ).toJson(),
        ),
      ),
      after: tip,
    );

    // The loop's proposal to send it, then the airlock's allow of it.
    final callOf = ModelRequestEntryId(
      request: EntryId.parse(requestEntry.hex)!,
    );
    final proposal = await write(
      ActionProposedByAgentLoop.kind,
      utf8.encode(proposalBody(Program.askTheModel, callOf)),
      after: requestEntry,
    );
    final allow = decidedModelCall(
      callOf.request,
      trajectory: TrajectoryId.parse(trajectory)!,
      granted: CallGoesAsStartingModel(
        ModelAndSignIn(signIn: seat, model: haiku),
        rules: EntryId.parse('c1' * 32)!,
      ),
      previous: requestEntry,
    );
    expect(allow.proposed, EntryId.parse(proposal.hex));
    await write(AirlockDecisionOnAction.kind, allow.body);

    final driver = await fake.start(
      fake.script([init([]), delta('Hello'), result('Hello from the seat')]),
    );
    addTearDown(driver.close);
    final logged = <String>[];
    final takeLoop = takeLoopOfAllowedModelCalls(
      entries: ModelCallTakeEntries(run, me, logged.add),
      subscribe: reader.subscribe,
      write: writer.write,
      get: reader.get,
      driver: driver,
      log: logged.add,
      onProblem: (p) => fail('$p'),
    );
    final running = takeLoop.run();

    // The outcome, as the loop would find it.
    final outcome = await firstOf(Kind.outcomeOfProposedAction)
        .timeout(const Duration(seconds: 10));
    await takeLoop.close();
    await running;

    final read = readOutcomeOfProposedAction(utf8.decode(outcome.body))!;
    expect(read.proposed, EntryId.parse(proposal.hex));
    expect(jsonEncode(read.result), contains('Hello from the seat'));
    expect(fake.sentTurns, ['Hi']);
    expect(
      fake.noted('system-prompt'),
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
    final serving = await firstOf(Kind.driverProcessServing)
        .timeout(const Duration(seconds: 5));
    expect(DriverProcessServing.fromEntryBody(serving.body).run, run);
    expect(logged, isEmpty);
  });
}

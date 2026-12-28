import 'dart:io';

import 'package:is_claude_code_driver/is_claude_code_driver.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:test/test.dart';

import 'fake_claude.dart';

void main() {
  late FakeClaude fake;
  late String claude;

  setUp(() async {
    fake = await FakeClaude.create();
    claude = fake.script([init([]), result('ok')]);
  });
  tearDown(() => fake.delete());

  Future<void> expectAnswered({String systemPrompt = 'You are Cam.'}) async {
    final outcome = await call(fake.driver, systemPrompt: systemPrompt);
    expect((outcome as Ran<ModelOutput>).output.text, 'ok');
  }

  /// The one spare waiting once it has started and read its `initialize`.
  Future<({String pid, String scratch, String? systemPrompt})> spare() async {
    await fake.until(
      () =>
          fake.waiting.length == 1 && fake.waiting.single.systemPrompt != null,
    );
    return fake.waiting.single;
  }

  test('starts no spare unless asked', () async {
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    await expectAnswered();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fake.starts, hasLength(1));
  });

  test('the next call is read by the spare started for it', () async {
    final driver = await fake.start(claude, spares: 1);
    addTearDown(driver.close);
    await expectAnswered();
    final first = await spare();

    await expectAnswered();
    expect(fake.reads.last, first.pid);
    expect(Directory(first.scratch).existsSync(), isFalse);
    // And one more is started for the call after.
    final next = await spare();
    expect(next.pid, isNot(first.pid));
  });

  test('a call with earlier turns is read by the spare too, the turns '
      'written to it', () async {
    final driver = await fake.start(claude, spares: 1);
    addTearDown(driver.close);
    await expectAnswered();
    final first = await spare();

    final outcome = await call(
      fake.driver,
      request:
          '[{"role":"user","content":"hi"},{"role":"assistant","content":"ok"},'
          '{"role":"user","content":"more"}]',
    );
    expect((outcome as Ran<ModelOutput>).output.text, 'ok');
    expect(fake.reads.last, first.pid);
    // The notes hold the first call's message too, ahead of these.
    expect(fake.conversation.skip(1), [
      [
        'user',
        true,
        [
          {'type': 'text', 'text': 'hi'},
        ],
      ],
      [
        'assistant',
        false,
        [
          {'type': 'text', 'text': 'ok'},
        ],
      ],
      [
        'user',
        false,
        [
          {'type': 'text', 'text': 'more'},
        ],
      ],
    ]);
  });

  test('a spare serves only its own account, model and prompt', () async {
    final driver = await fake.start(claude, spares: 2);
    addTearDown(driver.close);
    await expectAnswered();
    final forCam = await spare();

    await expectAnswered(systemPrompt: 'You are Bo.');
    final reader = fake.starts.firstWhere((s) => s.pid == fake.reads.last);
    expect(reader.pid, isNot(forCam.pid));
    expect(
      reader.systemPrompt,
      'You are Bo.\n\n${ClaudeCodeDriver.aboutClaudeCode}',
    );
    await fake.until(() => fake.waiting.length == 2);
    expect(fake.waiting.map((s) => s.pid), contains(forCam.pid));
  });

  test('keeps spares for its number of combinations at most', () async {
    final log = <String>[];
    final driver = await fake.start(claude, spares: 1, log: log);
    addTearDown(driver.close);
    await expectAnswered();
    final forCam = await spare();

    await expectAnswered(systemPrompt: 'You are Bo.');
    await fake.until(() => !alive(forCam.pid));
    await fake.until(() => !Directory(forCam.scratch).existsSync());
    expect(
      (await spare()).systemPrompt,
      'You are Bo.\n\n${ClaudeCodeDriver.aboutClaudeCode}',
    );
    expect(log, loggedEndedKept('spare', 'more were kept than allowed'));
  });

  test('a spare past its lifetime is ended, not used', () async {
    var now = DateTime.utc(2026, 11, 24);
    final log = <String>[];
    final driver = await fake.start(
      claude,
      spares: 1,
      spareLifetime: const Duration(minutes: 30),
      clock: () => now,
      log: log,
    );
    addTearDown(driver.close);
    await expectAnswered();
    final old = await spare();

    now = now.add(const Duration(minutes: 30, seconds: 4));
    await expectAnswered();
    expect(fake.reads.last, isNot(old.pid));
    await fake.until(() => !alive(old.pid));
    expect(
      log,
      contains(
        '$teamAccount $haiku: ended a kept spare that waited 30 min 4 s: '
        'it reached its lifetime',
      ),
    );
  });

  test('a spare is ended at its lifetime though no call comes', () async {
    final folders = <Directory>[];
    final log = <String>[];
    final driver = await fake.start(
      claude,
      spares: 1,
      spareLifetime: const Duration(milliseconds: 300),
      createCallFolder: () async {
        final folder = await ClaudeCodeDriver.newFolderInSystemTemp();
        folders.add(folder);
        return folder;
      },
      log: log,
    );
    addTearDown(driver.close);
    await expectAnswered();
    // The call's folder, then the spare's. The spare may be ended before
    // the stand-in notes its start, so it is watched through its folder,
    // which the driver deletes once its `claude` has exited.
    await fake.until(() => folders.length == 2);
    await fake.until(() => !folders[1].existsSync());
    expect(log, loggedEndedKept('spare', 'it reached its lifetime'));
  });

  test('a spare whose start throws is logged, and the next call is still '
      'answered', () async {
    var folders = 0;
    final log = <String>[];
    final driver = await fake.start(
      claude,
      spares: 1,
      // The second folder is the spare's.
      createCallFolder: () async {
        if (++folders == 2) throw StateError('no folder for the spare');
        return ClaudeCodeDriver.newFolderInSystemTemp();
      },
      log: log,
    );
    addTearDown(driver.close);
    await expectAnswered();
    await fake.until(() => log.any((line) => line.contains('no folder')));
    await expectAnswered();
    expect(
      log,
      contains(
        'ALARM: $teamAccount $haiku: keeping a spare failed: '
        'Bad state: no folder for the spare',
      ),
    );
  });

  test('ending a kept spare that throws at once is logged, and the next '
      'call is still answered', () async {
    final log = <String>[];
    final driver = await fake.start(
      claude,
      spares: 1,
      spareLifetime: const Duration(milliseconds: 300),
      // Thrown before ending the spare reaches anything it awaits.
      onLog: (line) {
        if (line.contains('ended a kept spare')) {
          throw StateError('the log refused it');
        }
        log.add(line);
      },
    );
    addTearDown(driver.close);
    await expectAnswered();
    await fake.until(() => log.any((line) => line.contains('refused it')));
    expect(
      log,
      contains(
        'ALARM: ending a kept claude failed: Bad state: the log refused it',
      ),
    );
    await expectAnswered();
  });

  test('a spare that exited is not used', () async {
    final log = <String>[];
    final driver = await fake.start(claude, spares: 1, log: log);
    addTearDown(driver.close);
    await expectAnswered();
    final dead = await spare();

    Process.killPid(int.parse(dead.pid), ProcessSignal.sigkill);
    await fake.until(() => !alive(dead.pid));
    // The driver learns of the exit when the process is reaped.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await expectAnswered();
    expect(fake.reads, hasLength(2));
    expect(fake.reads.last, isNot(dead.pid));
    expect(log, loggedEndedKept('spare', 'claude code had exited'));
  });

  test('calls at once each get a claude of their own', () async {
    final log = <String>[];
    final driver = await fake.start(claude, spares: 1, log: log);
    addTearDown(driver.close);
    await expectAnswered();
    await spare();

    await Future.wait([expectAnswered(), expectAnswered(), expectAnswered()]);
    expect(fake.reads, hasLength(4));
    expect(fake.reads.toSet(), hasLength(4));
    // Each call starts a spare for the same key, so later ones replace
    // earlier ones.
    await fake.until(
      () => loggedEndedKept(
        'spare',
        'a new spare replaced it',
      ).matches(log, <Object?, Object?>{}),
    );
  });

  test('close ends every spare and deletes its folder', () async {
    final driver = await fake.start(claude, spares: 1);
    await expectAnswered();
    final waiting = await spare();

    await driver.close();
    expect(alive(waiting.pid), isFalse);
    expect(Directory(waiting.scratch).existsSync(), isFalse);
  });
}

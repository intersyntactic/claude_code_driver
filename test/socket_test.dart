import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:is_claude_code_driver/is_claude_code_driver.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';
import 'package:test/test.dart';

import 'fake_claude.dart';

void main() {
  late FakeClaude fake;
  late String claude;

  setUp(() async {
    fake = await FakeClaude.create();
    claude = fake.script([
      init([]),
      delta('hel'),
      delta('lo'),
      result('hello'),
    ]);
  });
  tearDown(() => fake.delete());

  test('asks for its caller, streaming the reply back', () async {
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    final (outcome, reported) = await call(fake.socket);
    expect((outcome as Ran<ModelReply>).output.text, 'hello');
    expect([for (final p in reported) p.text], ['hel', 'lo']);
    expect(fake.sentTurns, ['hello']);
    expect(
      fake.noted('system-prompt'),
      'You are Cam.\n\n${ClaudeCodeDriver.aboutClaudeCode}',
    );
  });

  test('carries a refusal back across the socket', () async {
    final driver = await fake.start(
      fake.script([init([]), result('no', error: true)], exit: 1),
    );
    addTearDown(driver.close);
    final (outcome, _) = await call(fake.socket);
    expect(
      outcome,
      isA<StoppedPartway<ModelReply>>().having(
        (s) => s.why,
        'why',
        'claude: no',
      ),
    );
  });

  test('answers the probe {} without asking the model', () async {
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    expect(
      (await rawCall(fake.socket, '{}')).trim(),
      '{"kind":"finished","outcome":{"kind":"nothingRan",'
      '"why":"not a call: `signIn` is not a string"}}',
    );
    expect(fake.ran, isFalse);
  });

  test('refuses a call with a key it does not expect', () async {
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    expect(
      await rawCall(
        fake.socket,
        '{"signIn":"nick","model":"m","systemPrompt":"","request":"x",'
        '"effort":"high"}',
      ),
      allOf(contains('not a call: '), contains('`effort`')),
    );
    expect(fake.ran, isFalse);
  });

  test('refuses a sign-in that is not a name', () async {
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    expect(
      await rawCall(
        fake.socket,
        '{"signIn":"Nick!","model":"m","systemPrompt":"","request":"x"}',
      ),
      contains('not a call: `signIn` is not a model sign-in'),
    );
    expect(fake.ran, isFalse);
  });

  test('stops the call when its caller goes mid-reply, and goes on '
      'serving', () async {
    final log = <String>[];
    final driver = await fake.start(
      fake.script([
        init([]),
        for (var i = 0; i < 20; i++) delta('$i '),
        result('never read'),
      ], pause: const Duration(milliseconds: 300)),
      log: log,
    );
    addTearDown(driver.close);
    final s = await Socket.connect(
      InternetAddress(fake.socket.path, type: InternetAddressType.unix),
      0,
    );
    s.add(
      utf8.encode(
        jsonEncode(
          ModelCall(
            signIn: seat,
            model: haiku,
            systemPrompt: 'You are Cam.',
            request: '[{"role":"user","content":"hello"}]',
          ).toJson(),
        ),
      ),
    );
    await s.flush();
    await s.close();
    // Gone, fully, once the first piece of the reply has arrived.
    await utf8.decoder.bind(s).firstWhere((l) => l.contains('reported'));
    s.destroy();

    final pid = File('${fake.notes.path}/log')
        .readAsLinesSync()
        .first
        .split(' ')[1];
    // The model would go on writing for six seconds; the driver stops it.
    final stopping = Stopwatch()..start();
    while (alive(pid) && stopping.elapsed < const Duration(seconds: 3)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(alive(pid), isFalse);

    fake.script([init([]), delta('hello'), result('hello')]);
    final (outcome, _) = await call(fake.socket);
    expect((outcome as Ran<ModelReply>).output.text, 'hello');
    expect(log, isNot(contains(startsWith('ALARM'))));
  });

  test('answers nothing ran when the folder for a call cannot be made, and '
      'goes on serving', () async {
    var failNext = true;
    final driver = await fake.start(
      claude,
      createCallFolder: () {
        if (!failNext) return ClaudeCodeDriver.newFolderInSystemTemp();
        failNext = false;
        throw const FileSystemException('No space left on device');
      },
    );
    addTearDown(driver.close);
    final (refused, _) = await call(fake.socket);
    expect(
      refused,
      isA<NothingRan>().having(
        (n) => n.why,
        'why',
        'claude code could not be set up: No space left on device',
      ),
    );
    final (outcome, _) = await call(fake.socket);
    expect((outcome as Ran<ModelReply>).output.text, 'hello');
  });

  test('stops partway when claude does not start and its folder cannot be '
      'deleted', () async {
    final parent = await Directory('${fake.dir.path}/locked').create();
    addTearDown(() => Process.runSync('chmod', ['755', parent.path]));
    final driver = await fake.start(
      '${fake.dir.path}/no-such-claude',
      createCallFolder: () async {
        final folder = await parent.createTemp('call');
        // The folder can no longer be removed from its parent.
        Process.runSync('chmod', ['555', parent.path]);
        return folder;
      },
    );
    addTearDown(driver.close);
    final (outcome, _) = await call(fake.socket);
    expect(
      outcome,
      isA<StoppedPartway<ModelReply>>().having(
        (s) => s.why,
        'why',
        allOf(
          startsWith('claude code did not start'),
          contains('could not be deleted'),
        ),
      ),
    );
  });

  test('answers stopped partway, and logs an alarm, for an error it does not '
      'expect, and goes on serving', () async {
    final log = <String>[];
    var failNext = true;
    final driver = await fake.start(
      claude,
      log: log,
      createCallFolder: () {
        if (!failNext) return ClaudeCodeDriver.newFolderInSystemTemp();
        failNext = false;
        throw StateError('unexpected');
      },
    );
    addTearDown(driver.close);
    final (failed, _) = await call(fake.socket);
    expect(
      failed,
      isA<StoppedPartway<ModelReply>>().having(
        (s) => s.why,
        'why',
        'the driver failed: Bad state: unexpected',
      ),
    );
    expect(log, [startsWith('ALARM: the driver failed')]);
    final (outcome, _) = await call(fake.socket);
    expect((outcome as Ran<ModelReply>).output.text, 'hello');
  });

  test('refuses a call nested past the JSON depth limit, and goes on '
      'serving', () async {
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    // The object counts as one level, so 511 lists inside it is 512 levels.
    String nested(int lists) => '{"signIn":${'[' * lists}${']' * lists}}';
    expect(
      await rawCall(fake.socket, nested(511)),
      allOf(contains('not a call: '), isNot(contains('nested more than'))),
    );
    expect(
      await rawCall(fake.socket, nested(512)),
      allOf(
        contains('nothingRan'),
        contains('not a call: '),
        contains('nested more than'),
      ),
    );
    expect(fake.ran, isFalse);
    final (outcome, _) = await call(fake.socket);
    expect((outcome as Ran<ModelReply>).output.text, 'hello');
  });

  test('refuses a call too large to carry', () async {
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    expect(
      await rawCall(fake.socket, ' ' * (ClaudeCodeDriver.maxCall + 1)),
      contains('call too large'),
    );
    expect(fake.ran, isFalse);
  });

  test('closes on any other user, unanswered', () async {
    final driver = await fake.start(
      claude,
      caller: UserId.parse(me.number + 1)!,
    );
    addTearDown(driver.close);
    expect(await rawCall(fake.socket, jsonEncode({})), isEmpty);
    expect(fake.ran, isFalse);
  });

  test('allows only the caller as the kernel reports each peer', () async {
    final caller = UserId.parse(1001)!;
    // What Linux's SO_PEERCRED writes: pid, uid, gid, 32 bits each.
    // A null uid is a short answer; -1 is the kernel refusing the read.
    SocketUserReader peerIs(int? uid) => SocketUserReader(
      kernel: Kernel.linux,
      readOption: (_, _) => switch (uid) {
        null => Uint8List(4),
        -1 => throw const SocketException(
          'getsockopt failed',
          osError: OSError('Bad file\ndescriptor', 9),
        ),
        final uid =>
          (ByteData(12)
                ..setUint32(0, 42, Endian.host)
                ..setUint32(4, uid, Endian.host)
                ..setUint32(8, uid, Endian.host))
              .buffer
              .asUint8List(),
      },
      overflowUid: () => 65534,
    );
    for (final (uid, asked, logged) in [
      (1001, true, null),
      (1002, false, 'not allowed: user 1002 is not one of {1001}'),
      (65534, false, 'unread: the kernel reported the overflow uid 65534'),
      (4294967295, false, 'unread: the kernel reported uid 4294967295'),
      (null, false, 'unread: the kernel answered 4 bytes of a 12-byte'),
      (-1, false, 'errno = 9'),
    ]) {
      final log = <String>[];
      final driver = await fake.start(
        claude,
        caller: caller,
        socketUserReader: peerIs(uid),
        log: log,
      );
      final (outcome, _) = await call(fake.socket);
      await driver.close();
      expect(outcome is Ran<ModelReply>, asked, reason: 'peer $uid');
      expect(fake.ran, asked, reason: 'peer $uid');
      expect(
        log,
        logged == null
            ? isEmpty
            : [
                allOf(
                  startsWith('refused a peer: '),
                  contains(logged),
                  isNot(contains('\n')),
                ),
              ],
        reason: 'peer $uid',
      );
      if (fake.ran) fake.notes.listSync().forEach((f) => f.deleteSync());
    }
  });

  test('will not start over a socket something listens on', () async {
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    expect(() => fake.start(claude), throwsStateError);
  });

  test('replaces a socket file nothing listens on', () async {
    final first = await fake.start(claude);
    // Leave the file behind, as a killed driver would.
    await first.close();
    fake.socket.createSync();
    final driver = await fake.start(claude);
    addTearDown(driver.close);
    final (outcome, _) = await call(fake.socket);
    expect(outcome, isA<Ran<ModelReply>>());
  });
}

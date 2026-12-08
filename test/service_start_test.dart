import 'dart:io';

import 'package:test/test.dart';

/// The service's start checks, run as the real binary: each configuration it
/// can't start under exits 78 and says why, before it serves anything.
void main() {
  late Directory credentials;

  setUpAll(() async {
    credentials = await Directory.systemTemp.createTemp('service-start');
  });

  tearDownAll(() => credentials.delete(recursive: true));

  /// Runs the service with only [env] (and what it needs to find `id`).
  Future<ProcessResult> start(Map<String, String> env) => Process.run(
    Platform.resolvedExecutable,
    ['bin/service.dart'],
    environment: {
      'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
      'HOME': Platform.environment['HOME'] ?? '/',
      ...env,
    },
    includeParentEnvironment: false,
  ).timeout(const Duration(seconds: 60));

  const run = '0123456789abcdef0123456789abcdef';
  final unit = {
    'DRIVER_NAME': 'claude-code-driver',
    'INVOCATION_ID': run,
    'LOGBOOK_READ_SOCKET': '/nonexistent/r.sock',
    'LOGBOOK_WRITE_SOCKET': '/nonexistent/w.sock',
  };

  void refuses(String what, Map<String, String> env, String why) =>
      test('it will not start $what', () async {
        final result = await start({
          'CREDENTIALS_DIRECTORY': credentials.path,
          ...env,
        });
        expect(result.exitCode, 78, reason: '${result.stderr}');
        expect('${result.stderr}', contains(why));
      });

  refuses(
    'without DRIVER_NAME',
    {...unit}..remove('DRIVER_NAME'),
    'DRIVER_NAME is not set',
  );

  for (final other in ['two words', 'web-driver', 'chat-gpt-driver']) {
    refuses('naming $other, which is not the driver it serves', {
      ...unit,
      'DRIVER_NAME': other,
    }, 'DRIVER_NAME is $other; this program serves only claude-code-driver');
  }

  for (final name in [
    'CLAUDE_CODE_DRIVER_SOCKET',
    'CLAUDE_CODE_DRIVER_CALLER',
  ]) {
    refuses('when $name is set, as a unit set up for the socket would be', {
      ...unit,
      name: 'x',
    }, '$name is set; the driver has no socket, only the logbook');
  }

  refuses(
    'without INVOCATION_ID',
    {...unit}..remove('INVOCATION_ID'),
    'INVOCATION_ID is not a run id',
  );

  refuses('with an INVOCATION_ID that is not a run', {
    ...unit,
    'INVOCATION_ID': 'not-a-run',
  }, 'INVOCATION_ID is not a run id');

  for (final name in ['LOGBOOK_READ_SOCKET', 'LOGBOOK_WRITE_SOCKET']) {
    refuses('without $name', {...unit}..remove(name), '$name is not set');
  }

  test('it will not start without CREDENTIALS_DIRECTORY', () async {
    final result = await start(unit);
    expect(result.exitCode, 78, reason: '${result.stderr}');
    expect('${result.stderr}', contains('CREDENTIALS_DIRECTORY is not set'));
  });
}

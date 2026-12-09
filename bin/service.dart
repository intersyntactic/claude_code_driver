/// Runs the Claude Code driver as a unit of the `claude-code-driver`
/// driver, taking the model calls the airlock allows it from the logbook:
///
///     DRIVER_NAME=claude-code-driver \
///       LOGBOOK_READ_SOCKET=/run/intersyntactic-logbook-read/logbook.sock \
///       LOGBOOK_WRITE_SOCKET=/run/intersyntactic-logbook/logbook.sock \
///       CREDENTIALS_DIRECTORY=... \
///       dart run is_claude_code_driver:service
///
/// `DRIVER_NAME` must name `claude-code-driver`: this program asks only
/// through Claude Code seats, so it never serves another driver. It needs
/// systemd's `INVOCATION_ID`, and writes the driver's serving entry once its
/// start checks pass. systemd sets `CREDENTIALS_DIRECTORY` from
/// `LoadCredential=`.
///
/// `CLAUDE_CODE_DRIVER_CLAUDE` is the `claude` executable, `claude` on PATH
/// when unset; it must be 2.1.311 or later, or 2.1.112.
/// `CLAUDE_CODE_DRIVER_SPARES` is how many combinations of sign-in, model
/// and system prompt keep a `claude` started and waiting, 0 when unset.
/// `CLAUDE_CODE_DRIVER_LIVE_SESSIONS` is how many `claude`s are kept running
/// for their trajectory's next step, 0 when unset.
/// `CLAUDE_CODE_DRIVER_SESSION_LIFETIME_SECONDS` and
/// `CLAUDE_CODE_DRIVER_SPARE_LIFETIME_SECONDS` are how long a kept session
/// or a spare waits before it is ended, 1800 (30 minutes) when unset.
///
/// Exits 78 when it cannot start as configured, or when the logbook refuses
/// its serving entry or its subscription, which a restart would not change.
/// Closes cleanly on SIGTERM or SIGINT, once the calls already being made
/// have their outcomes.
library;

import 'dart:async';
import 'dart:io';

import 'package:claude_code_runner/claude_code_runner.dart';
import 'package:is_airlock_api/is_airlock_api.dart' show UnitRun;
import 'package:is_claude_code_driver/is_claude_code_driver.dart';
import 'package:is_driver_unit_take_loop/is_driver_unit_take_loop.dart'
    show ServingRefused;
import 'package:is_logbook_client/is_logbook_client.dart';
import 'package:is_logbook_format/is_logbook_format.dart' show DriverName;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_unix_socket_user_check/is_unix_socket_user_check.dart';

Future<void> main() async {
  // Watched before anything else, so a stop during start-up is caught
  // rather than killing the process before it can close.
  final stop = _stopSignal();
  var stopRequested = false;
  unawaited(stop.then((_) => stopRequested = true));
  final env = Platform.environment;
  final name = env['DRIVER_NAME'] ?? _fail('DRIVER_NAME is not set');
  if (DriverName.parse(name) != claudeCodeDriver.name) {
    _fail(
      'DRIVER_NAME is $name; this program serves only '
      '${claudeCodeDriver.name}',
    );
  }
  for (final socketWay in [
    'CLAUDE_CODE_DRIVER_SOCKET',
    'CLAUDE_CODE_DRIVER_CALLER',
  ]) {
    if (env.containsKey(socketWay)) {
      _fail('$socketWay is set; the driver has no socket, only the logbook');
    }
  }
  final run =
      UnitRun.fromEnvironment(env) ??
      _fail('INVOCATION_ID is not a run id (${env['INVOCATION_ID']})');
  final [readSocket, writeSocket, credentials] = [
    for (final name in [
      'LOGBOOK_READ_SOCKET',
      'LOGBOOK_WRITE_SOCKET',
      'CREDENTIALS_DIRECTORY',
    ])
      env[name] ?? _fail('$name is not set'),
  ];
  final number = _ownUid();
  final user =
      UserId.parse(number) ?? _fail('runs as uid $number, which names no one');
  final claude = env['CLAUDE_CODE_DRIVER_CLAUDE'] ?? 'claude';
  final version =
      await ClaudeCodeVersion.of(claude) ??
      _fail('$claude --version did not answer with a version');
  final flags =
      ClaudeCodeFlags.forVersion(version) ??
      _fail('claude $version is neither 2.1.311 or later nor 2.1.112');
  final spares = _count(env, 'CLAUDE_CODE_DRIVER_SPARES');
  final liveSessions = _count(env, 'CLAUDE_CODE_DRIVER_LIVE_SESSIONS');
  final sessionLifetime = _lifetime(
    env,
    'CLAUDE_CODE_DRIVER_SESSION_LIFETIME_SECONDS',
  );
  final spareLifetime = _lifetime(
    env,
    'CLAUDE_CODE_DRIVER_SPARE_LIFETIME_SECONDS',
  );
  final Map<ModelSignInName, ClaudeCodeSignIn> signIns;
  try {
    signIns = await loadSignIns(Directory(credentials));
  } on Exception catch (e) {
    _fail('$e');
  }
  if (signIns.isEmpty) _fail('no model sign-ins in $credentials');
  final ClaudeCodeDriver driver;
  try {
    driver = await ClaudeCodeDriver.start(
      signIns,
      flags: flags,
      claude: claude,
      spares: spares,
      spareLifetime: spareLifetime,
      liveSessions: liveSessions,
      sessionLifetime: sessionLifetime,
      log: stdout.writeln,
    );
  } on Object catch (e) {
    _fail('$e');
  }
  final reader = LogbookReader(readSocket);
  final takeLoop = takeLoopOfAllowedModelCalls(
    entries: ModelCallTakeEntries(run, user, stdout.writeln),
    subscribe: reader.subscribe,
    write: LogbookWriter(writeSocket).write,
    get: reader.get,
    driver: driver,
    log: stdout.writeln,
  );
  stdout.writeln(
    'taking model calls allowed to ${claudeCodeDriver.name} from the '
    'logbook as uid $number, run ${run.id}, claude $version, '
    'model sign-ins: ${signIns.keys.join(' ')}, '
    'spares: $spares for ${spareLifetime.inSeconds}s, '
    'live sessions: $liveSessions for ${sessionLifetime.inSeconds}s',
  );
  // A stop during start-up exits before the serving entry is written, so the
  // logbook never shows a process that served and took nothing.
  if (stopRequested) {
    await driver.close();
    exit(0);
  }
  // close() waits for the calls already being made and their outcomes, so a
  // stop during a call lets it finish rather than spending it twice. run()
  // can return before that, so the exit waits on close(), not on run().
  final stopped = stop.then((_) async {
    await takeLoop.close();
    await driver.close();
  });
  try {
    await takeLoop.run();
  } on ServingRefused catch (e) {
    await _closeAndFail(takeLoop.close, driver, '$e');
  } on ReadRefused catch (e) {
    await _closeAndFail(
      takeLoop.close,
      driver,
      'the logbook refused its subscription: ${e.why}',
    );
  }
  await stopped;
  exit(0);
}

/// Ends the take loop and [driver], so no kept `claude` or working folder
/// outlives the process, then exits 78 saying [why].
Future<Never> _closeAndFail(
  Future<void> Function() closeTakeLoop,
  ClaudeCodeDriver driver,
  String why,
) async {
  await closeTakeLoop();
  await driver.close();
  _fail(why);
}

/// Completes on the first SIGTERM or SIGINT.
Future<void> _stopSignal() {
  final stop = Completer<void>();
  for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
    signal.watch().listen((_) {
      if (!stop.isCompleted) stop.complete();
    });
  }
  return stop.future;
}

int _ownUid() =>
    int.tryParse('${Process.runSync('id', ['-u']).stdout}'.trim()) ??
    _fail('id -u gave no uid');

/// The whole number of seconds [name] sets, 30 minutes when unset.
Duration _lifetime(Map<String, String> env, String name) {
  final setting = env[name];
  if (setting == null) return const Duration(minutes: 30);
  final seconds = int.tryParse(setting);
  if (seconds == null || seconds <= 0) {
    _fail('$name is not a whole number of seconds above 0: $setting');
  }
  return Duration(seconds: seconds);
}

/// The count the variable [name] in [env] sets, 0 when unset.
int _count(Map<String, String> env, String name) {
  final setting = env[name];
  final count = setting == null ? 0 : int.tryParse(setting);
  if (count == null || count < 0) _fail('$name is not a count: $setting');
  return count;
}

Never _fail(String why) {
  stderr.writeln('is_claude_code_driver service: $why');
  exit(78);
}

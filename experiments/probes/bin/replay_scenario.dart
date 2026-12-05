import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:claude_code_driver_probes/probe_switches.dart';
import 'package:claude_code_driver_probes/stand_in_mcp_server.dart';

/// `replay_scenario <scenario.json> <out.jsonl> <claude>`: runs claude the
/// way the driver does (the SDK stand-in MCP server, permission prompts on
/// stdio and never answered, `ENABLE_TOOL_SEARCH=false`), plants the
/// scenario's transcript, writes its stdin lines, and kills claude at the
/// first `message_stop` or the last user line's `result`. Raw stdout goes
/// to `<out.jsonl>`.
///
/// Scenario: `{"system", "model", "tools": [{name, description,
/// inputSchema}], "transcript": [{"role", "content"}] (may be empty),
/// "stdin": [line objects]}`.
///
/// Environment: PORT sends claude to a stand-in API on that port, otherwise
/// the real one with the setup token in T. WORK is a fixed working folder
/// shared by every run. PASS_ENV=A,B copies those variables to claude.
/// DEADLINE_SECONDS (default 300) kills claude if the run hasn't ended by
/// then, and writes `DEADLINE` to `<out.jsonl>`. MCP_CONFIG replaces the `--mcp-config` JSON; its server must still be
/// the SDK server [standInServerName], which this program answers. The
/// switches STEP, STATUS and OLD are in [ProbeSwitch]; with OLD, `<claude>`
/// may be `node` with cli.js in CLIJS.
Future<void> main(List<String> args) async {
  final (:system, :model, :tools, :transcript, :stdinLines) = scenarioFromJson(
    jsonDecode(File(args[0]).readAsStringSync()),
  );
  final out = File(args[1]).openWrite();
  final claude = args[2];
  final env = Platform.environment;
  final port = env['PORT'];
  final dir = await Directory.systemTemp.createTemp('histprobe');
  final config = await Directory('${dir.path}/home/.claude')
      .create(recursive: true);
  final work = await Directory(env['WORK'] ?? '${dir.path}/w')
      .create(recursive: true);
  await File('${dir.path}/system-prompt').writeAsString(system);

  String? session;
  if (transcript.isNotEmpty) {
    session = '11111111-2222-4333-8444-555555555555';
    final project = (await work.resolveSymbolicLinks()).replaceAll(
      RegExp('[^A-Za-z0-9]'),
      '-',
    );
    final ts = DateTime.now().toUtc().toIso8601String();
    String id(int i) =>
        '00000000-0000-4000-8000-${i.toRadixString(16).padLeft(12, '0')}';
    final lines = [
      for (final (i, (:role, :content)) in transcript.indexed)
        jsonEncode({
          'type': role,
          'uuid': id(i),
          'parentUuid': i == 0 ? null : id(i - 1),
          'sessionId': session,
          'timestamp': ts,
          'message': {'role': role, 'content': content},
        }),
    ];
    final file = File('${config.path}/projects/$project/$session.jsonl');
    await file.parent.create(recursive: true);
    await file.writeAsString('${lines.join('\n')}\n');
  }

  final p = await Process.start(
    claude,
    [
      ?env['CLIJS'],
      '-p',
      '--tools',
      '',
      if (!ProbeSwitch.old.isOn) ...['--restricted', '--safe-mode'],
      '--strict-mcp-config',
      '--mcp-config',
      env['MCP_CONFIG'] ?? standInMcpConfig,
      '--setting-sources',
      '',
      '--disable-slash-commands',
      '--no-session-persistence',
      '--input-format',
      'stream-json',
      '--output-format',
      'stream-json',
      '--verbose',
      '--include-partial-messages',
      '--model',
      model,
      '--system-prompt-file',
      '${dir.path}/system-prompt',
      '--permission-prompt-tool',
      'stdio',
      if (session != null) ...['--resume', session],
    ],
    workingDirectory: work.path,
    environment: {
      'PATH': '/usr/bin:/bin:/opt/homebrew/bin',
      'HOME': '${dir.path}/home',
      'CLAUDE_CONFIG_DIR': config.path,
      'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC': '1',
      'DISABLE_AUTO_COMPACT': '1',
      'ENABLE_TOOL_SEARCH': 'false',
      for (final name in (env['PASS_ENV'] ?? '').split(',')) name: ?env[name],
      if (port != null) ...{
        'ANTHROPIC_BASE_URL': 'http://127.0.0.1:$port',
        'ANTHROPIC_API_KEY': 'sk-fake',
      } else
        'CLAUDE_CODE_OAUTH_TOKEN': env['T']!,
    },
    includeParentEnvironment: false,
  );
  void send(Object m) => p.stdin.writeln(jsonEncode(m));

  // LATE_TOOLS names a JSON file of tools that join the stand-in's list
  // after stdin line LATE_AFTER (from 0), when the server tells claude its
  // list changed.
  final lateTools = switch (env['LATE_TOOLS']) {
    final String path => switch (jsonDecode(File(path).readAsStringSync())) {
      final List<Object?> late => late,
      _ => throw const FormatException('LATE_TOOLS is not a JSON list'),
    },
    null => const <Object?>[],
  };
  final lateAfter = int.tryParse(env['LATE_AFTER'] ?? '');
  var listed = tools;
  // STOP_AFTER=n keeps claude running until its nth model reply, so a
  // scenario can ask more than once; each user line then waits for its
  // result before the next line goes.
  final stopAfter = int.tryParse(env['STOP_AFTER'] ?? '') ?? 1;
  var replies = 0;

  final done = Completer<void>();
  var stopped = false;
  void stop() {
    stopped = true;
    p.kill(ProcessSignal.sigkill);
  }

  // One deadline for the whole run: a claude waiting on a permission that is
  // never answered sends no result, so no later step would end it.
  final deadline = Duration(
    seconds: int.tryParse(env['DEADLINE_SECONDS'] ?? '') ?? 300,
  );
  final deadlineTimer = Timer(deadline, () {
    if (stopped) return;
    out.writeln('DEADLINE ${deadline.inSeconds} s');
    stop();
  });
  var results = 0;
  final userLines = [
    for (final l in stdinLines)
      if (l case {'type': 'user'}) l,
  ].length;
  p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
    line,
  ) {
    out.writeln(line);
    final Object? e;
    try {
      e = jsonDecode(line);
    } on FormatException {
      return;
    }
    if (controlResponseFor(e, listed) case final response?) send(response);
    // A user line with shouldQuery false is acknowledged by a result of no
    // turns, so only the last user line's result ends the run.
    if (e case {'type': 'result'}) results++;
    final end = switch (e) {
      {'type': 'stream_event', 'event': {'type': 'message_stop'}} =>
        ++replies >= stopAfter,
      {'type': 'result'} => results >= userLines,
      _ => false,
    };
    if (!stopped && end) stop();
  }, onDone: done.complete);
  p.stderr.transform(utf8.decoder).listen((s) => out.writeln('STDERR $s'));

  await Future<void>.delayed(const Duration(seconds: 2));
  if (ProbeSwitch.status.isOn) {
    send({
      'type': 'control_request',
      'request_id': 'status1',
      'request': {'subtype': 'mcp_status'},
    });
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  final writing = Stopwatch()..start();
  for (final (i, line) in stdinLines.indexed) {
    if (stopped) break;
    final before = results;
    send(line);
    final appendOnly = switch (line) {
      {'type': 'user', 'shouldQuery': false} => true,
      _ => false,
    };
    final isUser = switch (line) {
      {'type': 'user'} => true,
      _ => false,
    };
    if (ProbeSwitch.step.isOn && appendOnly || stopAfter > 1 && isUser) {
      while (results == before && !stopped) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
    if (i == lateAfter) {
      listed = [...tools, ...lateTools];
      send(toolsListChanged);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }
  out.writeln('WROTE ${writing.elapsedMilliseconds} ms');
  await done.future;
  deadlineTimer.cancel();
  out.writeln('EXIT ${await p.exitCode}');
  await out.close();
  await dir.delete(recursive: true);
}

/// One scenario file, read once.
typedef Scenario = ({
  String system,
  String model,
  List<Object?> tools,
  List<({String role, Object? content})> transcript,
  List<Object> stdinLines,
});

/// [json] as a scenario; a missing or ill-typed field is a [FormatException].
Scenario scenarioFromJson(Object? json) => switch (json) {
  {
        'system': final String system,
        'tools': final List<Object?> tools,
        'transcript': final List<Object?> transcript,
        'stdin': final List<Object?> stdin,
      } &&
      final Map<String, Object?> all =>
    (
      system: system,
      model: switch (all['model']) {
        final String m => m,
        _ => 'claude-haiku-5-5',
      },
      tools: tools,
      transcript: [
        for (final e in transcript)
          switch (e) {
            {'role': final String role, 'content': final Object? content} => (
              role: role,
              content: content,
            ),
            _ => throw FormatException('a transcript entry: $e'),
          },
      ],
      stdinLines: [
        for (final l in stdin)
          l ?? (throw const FormatException('a null stdin line')),
      ],
    ),
  _ => throw const FormatException(
    'a scenario needs system, tools, transcript and stdin',
  ),
};

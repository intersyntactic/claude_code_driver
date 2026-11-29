import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:claude_code_driver_probes/stand_in_mcp_server.dart';

/// `resume_transcript_probe <port> <out> <claude command...>`: plants a
/// `--resume` transcript whose assistant turn calls tools, then sends a
/// user message on stdin, with the SDK stand-in offering fetch_page and
/// read_note. Raw stdout goes to `<out>`. Run beside
/// `stand_in_anthropic_api <port> <log> x plain`.
///
/// Environment: TOOLS is a comma list of tool names as the transcript
/// spells them (default mcp__standin__fetch_page). RESULTS and STDIN are
/// in [ResultsPlace] and [StdinContent].
Future<void> main(List<String> args) async {
  final port = args[0];
  final out = File(args[1]);
  final command = args.sublist(2);
  final env = Platform.environment;
  final names = (env['TOOLS'] ?? 'mcp__standin__fetch_page').split(',');
  final resultsPlace = ResultsPlace.parse(env['RESULTS']);
  final stdinContent = StdinContent.parse(env['STDIN']);
  final dir = await Directory.systemTemp.createTemp('resumeprobe');
  final config = await Directory('${dir.path}/home/.claude')
      .create(recursive: true);
  final work = await Directory('${dir.path}/w').create();
  await File('${dir.path}/system-prompt').writeAsString('Be terse.');

  const session = '11111111-2222-4333-8444-555555555555';
  final project = (await work.resolveSymbolicLinks()).replaceAll(
    RegExp('[^A-Za-z0-9]'),
    '-',
  );
  final ts = DateTime.now().toUtc().toIso8601String();
  Map<String, Object?> entry(int i, Role role, List<Object?> content) => {
    'type': role.name,
    'uuid': '00000000-0000-4000-8000-00000000000$i',
    'parentUuid': i == 0 ? null : '00000000-0000-4000-8000-00000000000${i - 1}',
    'sessionId': session,
    'timestamp': ts,
    'message': {
      'role': role.name,
      if (role == Role.assistant) ...{
        'id': 'msg_planted',
        'type': 'message',
        'model': 'claude-haiku-5-5',
        'stop_reason': 'tool_use',
      },
      'content': content,
    },
  };
  List<Object?> toolResults() => [
    for (final (i, _) in names.indexed)
      {
        'type': 'tool_result',
        'tool_use_id': 'toolu_planted$i',
        'content': [
          {'type': 'text', 'text': '[tool ran]\npage $i says hello'},
        ],
      },
  ];
  final file = File('${config.path}/projects/$project/$session.jsonl');
  await file.parent.create(recursive: true);
  final entries = [
    entry(0, Role.user, [
      {'type': 'text', 'text': 'Fetch the pages.'},
    ]),
    entry(1, Role.assistant, [
      {'type': 'text', 'text': 'Fetching.'},
      for (final (i, n) in names.indexed)
        {
          'type': 'tool_use',
          'id': 'toolu_planted$i',
          'name': n,
          'input': {'url': 'https://e.x/$i'},
        },
    ]),
    if (resultsPlace == ResultsPlace.transcript)
      entry(2, Role.user, toolResults()),
  ];
  await file.writeAsString('${entries.map(jsonEncode).join('\n')}\n');

  final p = await Process.start(
    command.first,
    [
      ...command.skip(1),
      '-p',
      '--tools',
      '',
      '--restricted',
      '--safe-mode',
      '--strict-mcp-config',
      '--mcp-config',
      standInMcpConfig,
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
      'claude-haiku-5-5',
      '--system-prompt-file',
      '../system-prompt',
      '--permission-prompt-tool',
      'stdio',
      '--resume',
      session,
    ],
    workingDirectory: work.path,
    environment: {
      'PATH': '/usr/bin:/bin:/opt/homebrew/bin',
      'HOME': '${dir.path}/home',
      'CLAUDE_CONFIG_DIR': config.path,
      'ANTHROPIC_BASE_URL': 'http://127.0.0.1:$port',
      'ANTHROPIC_API_KEY': 'sk-fake',
      'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC': '1',
      'DISABLE_AUTO_COMPACT': '1',
      'ENABLE_TOOL_SEARCH': 'false',
    },
    includeParentEnvironment: false,
  );
  final sink = out.openWrite();
  void send(Object m) => p.stdin.writeln(jsonEncode(m));
  final listed = [listedTool('fetch_page'), listedTool('read_note')];

  final done = Completer<void>();
  p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
    line,
  ) {
    sink.writeln(line);
    if (controlResponseFor(jsonDecode(line), listed) case final response?) {
      send(response);
    }
  }, onDone: done.complete);
  p.stderr.transform(utf8.decoder).listen((s) => sink.write('STDERR $s'));

  await Future<void>.delayed(const Duration(seconds: 2));
  send({
    'type': 'user',
    'message': {
      'role': 'user',
      'content': switch (stdinContent) {
        StdinContent.emptyList => <Object?>[],
        StdinContent.emptyString => '',
        StdinContent.results => [
          ...toolResults(),
          {'type': 'text', 'text': 'Summarise.'},
        ],
        StdinContent.text => [
          {'type': 'text', 'text': 'Summarise.'},
        ],
      },
    },
  });
  await Future<void>.delayed(const Duration(seconds: 4));
  await p.stdin.close();
  await done.future.timeout(const Duration(seconds: 10), onTimeout: p.kill);
  sink.writeln('EXIT ${await p.exitCode}');
  await sink.close();
  await dir.delete(recursive: true);
}

/// A transcript entry's role.
enum Role { user, assistant }

/// Where the planted tool calls' results go (RESULTS).
enum ResultsPlace {
  /// Sent on stdin with the next message (the default).
  stdin,

  /// Planted in the transcript after the call (RESULTS=transcript).
  transcript;

  static ResultsPlace parse(String? raw) =>
      values.asNameMap()[raw] ?? ResultsPlace.stdin;
}

/// What the stdin message holds (STDIN).
enum StdinContent {
  /// The tool results, then "Summarise." (the default, STDIN=results).
  results('results'),

  /// "Summarise." alone (STDIN=text).
  text('text'),

  /// An empty content list (STDIN=empty).
  emptyList('empty'),

  /// An empty content string (STDIN=emptystring).
  emptyString('emptystring');

  const StdinContent(this.wire);

  final String wire;

  static StdinContent parse(String? raw) =>
      {for (final c in values) c.wire: c}[raw] ?? StdinContent.results;
}

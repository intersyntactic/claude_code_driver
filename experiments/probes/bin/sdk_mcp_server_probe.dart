import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:claude_code_driver_probes/probe_switches.dart';
import 'package:claude_code_driver_probes/stand_in_mcp_server.dart';

/// `sdk_mcp_server_probe <port> <claude command...>`: runs claude with the
/// driver's flags (`--tools "" --restricted --safe-mode`, without the last
/// two under OLD) plus the SDK stand-in MCP server, which this program
/// answers over claude's stdin and stdout. Asks `mcp_status` before any
/// message, then sends one message, against a stand-in API on `<port>`.
/// Prints every stdout event with its time.
///
/// Environment: the switches OLD, PERM and NOSEARCH are in [ProbeSwitch];
/// NODE_BIN is a folder added to PATH, for a `node` that runs cli.js.
Future<void> main(List<String> args) async {
  final port = args[0];
  final command = args.sublist(1);
  final dir = await Directory.systemTemp.createTemp('sdkprobe');
  await Directory('${dir.path}/home/.claude').create(recursive: true);
  await Directory('${dir.path}/w').create();
  await File('${dir.path}/system-prompt').writeAsString('Be terse.');
  final sw = Stopwatch()..start();
  String t() => (sw.elapsedMilliseconds / 1000).toStringAsFixed(2);
  final p = await Process.start(
    command.first,
    [
      ...command.skip(1),
      '-p',
      '--tools',
      '',
      if (!ProbeSwitch.old.isOn) ...['--restricted', '--safe-mode'],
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
      if (ProbeSwitch.permissionPrompts.isOn) ...[
        '--permission-prompt-tool',
        'stdio',
      ],
    ],
    workingDirectory: '${dir.path}/w',
    environment: {
      'PATH': [
        '/usr/bin:/bin:/opt/homebrew/bin',
        ?Platform.environment['NODE_BIN'],
      ].join(':'),
      'HOME': '${dir.path}/home',
      'CLAUDE_CONFIG_DIR': '${dir.path}/home/.claude',
      'ANTHROPIC_BASE_URL': 'http://127.0.0.1:$port',
      'ANTHROPIC_API_KEY': 'sk-fake',
      'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC': '1',
      'DISABLE_AUTO_COMPACT': '1',
      if (ProbeSwitch.noToolSearch.isOn) 'ENABLE_TOOL_SEARCH': 'false',
    },
    includeParentEnvironment: false,
  );
  void send(Object m, String why) {
    print('${t()} IN  $why');
    p.stdin.writeln(jsonEncode(m));
  }

  final listed = [listedTool('fetch_page'), listedTool('read_note')];

  final done = Completer<void>();
  p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
    line,
  ) {
    final e = jsonDecode(line);
    final short = switch (e) {
      {'subtype': 'init', 'tools': final Object? tools} => jsonEncode(tools),
      _ when line.length > 200 => '${line.substring(0, 200)}…',
      _ => line,
    };
    print('${t()} OUT $short');
    if (controlResponseFor(e, listed) case final response?) {
      final method = switch (e) {
        {'request': {'message': {'method': final Object? m}}} => m,
        _ => null,
      };
      send(response, 'mcp answer to $method');
    }
  }, onDone: done.complete);
  p.stderr.transform(utf8.decoder).listen((s) => stderr.write('ERR $s'));

  await Future<void>.delayed(const Duration(seconds: 2));
  send({
    'type': 'control_request',
    'request_id': 's1',
    'request': {'subtype': 'mcp_status'},
  }, 'mcp_status');
  await Future<void>.delayed(const Duration(seconds: 1));
  send({
    'type': 'user',
    'message': {
      'role': 'user',
      'content': [
        {'type': 'text', 'text': 'Fetch two pages.'},
      ],
    },
  }, 'user message');
  await Future<void>.delayed(const Duration(seconds: 3));
  await p.stdin.close();
  await done.future.timeout(const Duration(seconds: 10), onTimeout: p.kill);
  print('exit ${await p.exitCode}');
  await dir.delete(recursive: true);
}

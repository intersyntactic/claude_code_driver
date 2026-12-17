import 'dart:io';

import 'package:checked_json/checked_json.dart';
import 'package:claude_code_driver_probes/probe_switches.dart';
import 'package:claude_code_as_model/claude_code_as_model.dart'
    show ClaudeCodeSetupToken;
import 'package:is_account_vocabulary/is_account_vocabulary.dart';
import 'package:is_claude_code_driver/is_claude_code_driver.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';

/// A whole tool loop through the driver against the real model: each
/// proposal is answered from a fixed table, until the model replies.
Future<void> main() async {
  final seat = Account.parse('seat-1')!;
  final model = ModelName.parse('claude-haiku-5-5')!;
  final token = ClaudeCodeSetupToken.parse(Platform.environment['T']!)!;
  final driver = await ClaudeCodeDriver.start(
    {seat: token},
    claude: Platform.environment['CLAUDE'] ?? '/opt/homebrew/bin/claude',
    path: '/usr/bin:/bin:/opt/homebrew/bin',
    log: (l) => print('LOG $l'),
  );
  final tools = [for (final t in LoopTool.values) t.offered];
  // BIG=1 pads each answer to a few thousand tokens, past the shortest
  // prefix the cache keeps.
  final pad = ProbeSwitch.big.isOn
      ? [
          for (var k = 0; k < 120; k++)
            'Line $k of the page: the ${k % 7} quick brown foxes jumped over '
                '${k * 3} lazy dogs near river ${k % 5}.',
        ].join(' ')
      : '';
  String answer(ToolCall call) => switch (LoopTool.called(call)?.answer) {
    final String answer => '$pad $answer',
    null => 'no such tool',
  };
  // ROUNDS=n runs the whole loop n times through one driver.
  final rounds = int.parse(Platform.environment['ROUNDS'] ?? '1');
  try {
    rounds:
    for (var round = 1; round <= rounds; round++) {
      print('round $round');
      final turns = <ModelInputItem>[
        const UserSaid(
          'Fetch https://e.x/b. It names a note: read that note, then tell me '
          'in one sentence what it says.',
        ),
      ];
      for (var step = 1; step <= 4; step++) {
        final sw = Stopwatch()..start();
        final outcome = await driver.ask(
          seat,
          model,
          'You are an agent. Use the tools. Never guess.',
          ModelRequest(tools: tools, items: turns),
        );
        final ms = sw.elapsedMilliseconds;
        switch (outcome) {
          case Ran(output: final ProposedToolCalls p):
            print(
              'step $step (${ms}ms): PROPOSED ${[for (final c in p.calls) '${c.name.asSent}${c.input.text}']} '
              'text="${p.text}" usage=${p.usage?.toJson()}',
            );
            turns.add(AgentCalledTools(text: p.text, calls: p.calls));
            for (final c in p.calls) {
              turns.add(ToolAnswered(callId: c.id, result: ToolRan(answer(c))));
            }
          case Ran(:final output):
            print(
              'step $step (${ms}ms): ${output.runtimeType} "${output.text}" '
              'usage=${output.usage?.toJson()}',
            );
            continue rounds;
          case NothingRan(:final why):
            print('step $step: NOTHING RAN: $why');
            break rounds;
          case StoppedPartway(:final why):
            print('step $step: STOPPED: $why');
            break rounds;
        }
      }
    }
  } finally {
    await driver.close();
  }
}

/// The two tools the loop offers, each with its fixed answer.
enum LoopTool {
  fetchPage(
    'fetch_page',
    'Fetch a web page and return its text.',
    'url',
    'The note you want is named zebra.',
  ),
  readNote(
    'read_note',
    'Read the note with this name.',
    'name',
    'Zebras sleep standing up.',
  );

  const LoopTool(this.wireName, this.description, this.field, this.answer);

  final String wireName;
  final String description;
  final String field;
  final String answer;

  OfferedTool get offered => OfferedTool(
    name: ToolName.of(wireName),
    description: description,
    inputSchema: JsonObject.of({
      'type': 'object',
      'properties': {
        field: {'type': 'string'},
      },
      'required': [field],
    }),
  );

  /// The tool [call] names, or null for one the loop never offered.
  static LoopTool? called(ToolCall call) {
    final name = ToolName.parse(call.name.asSent);
    for (final t in values) {
      if (ToolName.of(t.wireName) == name) return t;
    }
    return null;
  }
}

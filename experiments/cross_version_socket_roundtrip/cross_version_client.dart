import 'dart:io';

import 'package:is_claude_code_driver/service.dart';
import 'package:is_effects/is_effects.dart';

Future<void> main(List<String> args) async {
  final socket = ClaudeCodeDriverSocket(File(args.single));
  final seat = ModelSignInName.parse('nick-claude-team')!;
  final haiku = ModelName.parse('claude-haiku-5-5')!;
  for (final request in ['hello cross\r\nversion ✓', 'refuse']) {
    final progress = <Object?>[];
    final out = await socket.askTheModel(
      seat,
      haiku,
      ' sys\u0000tem ',
      request,
      report: progress.add,
    );
    print('progress=${progress.length} outcome=$out');
    if (out case Ran(:final output)) print('exact=${output.text == 'nick-claude-team|claude-haiku-5-5| sys\u0000tem |$request'}');
  }
}

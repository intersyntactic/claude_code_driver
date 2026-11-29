import 'dart:io';

import 'package:is_claude_code_driver/service.dart';
import 'package:is_effects/is_effects.dart';

final class Echo implements AsksTheModel {
  @override
  Future<Outcome<ModelReply>> askTheModel(
    ModelSignInName signIn,
    ModelName model,
    String systemPrompt,
    String request, {
    required Report report,
  }) async {
    if (request == 'refuse') return const Refused('claude: no');
    for (final word in request.split(' ')) {
      report(ReplyArriving(word));
    }
    return Ran(ModelReply('$signIn|$model|$systemPrompt|$request'));
  }
}

Future<void> main(List<String> args) async {
  final me = int.parse((Process.runSync('id', ['-u']).stdout as String).trim());
  await ClaudeCodeDriverService.start(Echo(), me, File(args.single));
  print('ready');
}

import 'dart:io';

import 'package:is_account_vocabulary/is_account_vocabulary.dart';
import 'package:claude_code_as_model/claude_code_as_model.dart';

/// Every file in [directory], each an account's credential named for the
/// account: what systemd's LoadCredential leaves in
/// `$CREDENTIALS_DIRECTORY`. A [FormatException] names the file that is
/// wrong and why, never its secret.
Future<Map<Account, ClaudeCodeCredential>> loadCredentials(
  Directory directory,
) async {
  final loaded = <Account, ClaudeCodeCredential>{};
  await for (final file in directory.list()) {
    if (file is! File) continue;
    final name = file.uri.pathSegments.last;
    final account =
        Account.parse(name) ??
        (throw FormatException('not an account name', name));
    try {
      loaded[account] = ClaudeCodeCredential.parse(await file.readAsString());
    } on FormatException catch (e) {
      throw FormatException('$account: ${e.message}');
    }
  }
  return loaded;
}

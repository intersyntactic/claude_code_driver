import 'dart:io';

import 'package:claude_code_as_model/claude_code_as_model.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';

/// Every file in [directory], each a sign-in's credential named for its
/// model sign-in: what systemd's LoadCredential leaves in
/// `$CREDENTIALS_DIRECTORY`. A [FormatException] names the file that is
/// wrong and why, never its secret.
Future<Map<ModelSignInName, ClaudeCodeSignIn>> loadSignIns(
  Directory directory,
) async {
  final loaded = <ModelSignInName, ClaudeCodeSignIn>{};
  await for (final file in directory.list()) {
    if (file is! File) continue;
    final name = file.uri.pathSegments.last;
    final signIn =
        ModelSignInName.parse(name) ??
        (throw FormatException('not a model sign-in name', name));
    try {
      loaded[signIn] = ClaudeCodeSignIn.parse(await file.readAsString());
    } on FormatException catch (e) {
      throw FormatException('$signIn: ${e.message}');
    }
  }
  return loaded;
}

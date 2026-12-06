/// Asks the model through claude_code_runner under a Claude Code seat, with
/// every built-in tool switched off, for the airlock alone. Holds each
/// seat's token, so no loop or logbook ever sees one.
library;

export 'src/claude_code_driver.dart' show ClaudeCodeDriver;
export 'src/credential.dart' show loadSignIns;

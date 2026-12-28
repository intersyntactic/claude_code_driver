/// Asks the model through claude_code_as_model under a Claude Code seat, with
/// every built-in tool switched off, for each model call the flight director
/// allows the claude-code-driver in the logbook. Holds each account's credential,
/// so no loop or logbook ever sees one.
library;

export 'src/claude_code_driver.dart' show ClaudeCodeDriver;
export 'src/credential.dart' show loadCredentials;
export 'src/live_text_sender.dart' show LiveTextSender, PassesLiveText;
export 'src/logbook_model_calls.dart'
    show
        GetsEntry,
        ModelCallTakeEntries,
        ModelCallToTake,
        askAsAllowed,
        claudeCodeDriver,
        maxTexts,
        readModelRequestTexts,
        retryingBriefFailures,
        takeLoopOfAllowedModelCalls;

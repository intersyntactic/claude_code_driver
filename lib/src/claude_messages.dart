import 'package:checked_json/checked_json.dart';
import 'package:claude_code_runner/claude_code_runner.dart' as runner;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';

/// The [ModelRequest] in [request], which takes one of two shapes:
/// - `{tools, turns}`, is_model_vocabulary's request;
/// - an array of `{"role":"user"|"assistant","content":"…"}`, as every
///   request was before tools, read as [UserSaid] and [AgentSaid] turns
///   with no tools.
///
/// A [FormatException] says what is wrong.
ModelRequest requestOf(String request) {
  final Object? json;
  try {
    json = decodeJsonRefusingDuplicateKeysAndUnsafeIntegers(request);
  } on FormatException catch (e) {
    throw FormatException('unreadable JSON: ${e.message}');
  }
  if (JsonObject.parse(json) != null) return _decoded(request);
  return switch (json) {
    final List<Object?> turns => ModelRequest(
      tools: const [],
      turns: [
        for (final (i, turn) in turns.indexed)
          switch (turn) {
            {'role': 'user', 'content': final String text}
                when turn.length == 2 =>
              UserSaid(text),
            {'role': 'assistant', 'content': final String text}
                when turn.length == 2 =>
              AgentSaid(text),
            _ => throw FormatException(
              'turn $i is not exactly a role of user or assistant and a '
              'string content',
            ),
          },
      ],
    ),
    _ => throw const FormatException(
      'neither {tools, turns} nor an array of turns',
    ),
  };
}

ModelRequest _decoded(String request) {
  final ModelRequest decoded;
  try {
    decoded = ModelRequest.decode(request);
  } on JsonFieldException catch (e) {
    throw FormatException('$e');
  }
  if (decoded.namedTools.isNotEmpty) {
    throw const FormatException(namedToolsRefused);
  }
  return decoded;
}

/// Why a request offering tools by name alone is refused: this driver
/// offers every tool in full, so it has no way to hold one back.
const namedToolsRefused = 'this driver offers no tool by name alone';

/// [tool] as the runner offers it, or a [FormatException] when its name is
/// longer than Claude Code can offer.
runner.OfferedTool offeredToolOf(OfferedTool tool) => runner.OfferedTool(
  name:
      runner.ToolName.parse(tool.name.value) ??
      (throw FormatException(
        'tool ${tool.name} is longer than the ${runner.longestToolName} '
        'characters Claude Code can offer',
      )),
  description: tool.description,
  inputSchema: tool.inputSchema,
);

/// [turns] as the messages Claude Code is handed, oldest first, each turn
/// a block of its own, turns of one side in a row one message. The last is
/// the person's or the tools' and is the one the model answers.
///
/// A tool call and its result are real `tool_use` and `tool_result`
/// blocks, so no turn's text can pass for a call, a result or another turn.
///
/// A [FormatException] names the turn that breaks a rule the Messages API
/// holds a conversation to: it ends on the user's side; every call is
/// answered once, by the turns straight after it, and those answers come
/// before anything the person says there. A turn carrying a continuation
/// is refused too: this driver never makes one, so it would be another
/// provider's, which the model here can't read. So is a call to a tool
/// whose name Claude Code could not have offered.
List<runner.ClaudeMessage> messagesOf(List<ModelTurn> turns) {
  if (turns.isEmpty) throw const FormatException('no turns');
  final messages = <runner.ClaudeMessage>[];
  var said = <runner.UserBlock>[];
  var agent = <runner.AssistantBlock>[];
  void endSaid() {
    if (said.isEmpty) return;
    messages.add(
      runner.UserMessage([
        ...said,
        if (said.last is runner.ToolResultBlock)
          const runner.TextBlock(endOfToolResultsLine),
      ]),
    );
    said = [];
  }

  void endAgent() {
    if (agent.isEmpty) return;
    messages.add(runner.AssistantMessage(agent));
    agent = [];
  }

  void addSaid(runner.UserBlock block) {
    endAgent();
    said.add(block);
  }

  void addAgent(runner.AssistantBlock block) {
    endSaid();
    agent.add(block);
  }

  // The calls of the last agent turn still waiting for an answer, and the
  // index of that turn.
  final waiting = <ToolCallId>{};
  var calledAt = -1;
  for (final (i, turn) in turns.indexed) {
    switch (turn) {
      case UserSaid(:final text):
        if (waiting.isNotEmpty) {
          throw FormatException(
            'turn $i: the person speaks before every call of turn '
            '$calledAt is answered',
          );
        }
        addSaid(runner.TextBlock(text));
      case ToolAnswered(:final callId, :final result):
        if (!waiting.remove(callId)) {
          throw FormatException(
            'turn $i answers $callId, which no call before it waits on',
          );
        }
        addSaid(
          runner.ToolResultBlock(
            toolUseId: _callId(callId, i),
            text: toolResultText(result),
            isError: result is! ToolRan,
          ),
        );
      case AgentSaid() || AgentCalledTools() when waiting.isNotEmpty:
        throw FormatException(
          'turn $i: the agent speaks before every call of turn $calledAt '
          'is answered',
        );
      case AgentSaid(:final text):
        if (text.isEmpty) throw FormatException('turn $i says nothing');
        addAgent(runner.TextBlock(text));
      case AgentCalledTools(:final text, :final calls, :final continuation):
        if (continuation != null) {
          throw FormatException(
            'turn $i carries a continuation this driver did not make',
          );
        }
        if (text.isNotEmpty) addAgent(runner.TextBlock(text));
        for (final call in calls) {
          if (!waiting.add(call.id)) {
            throw FormatException('turn $i calls ${call.id} twice');
          }
          addAgent(
            runner.ToolUseBlock(
              id: _callId(call.id, i),
              name:
                  runner.ToolName.parse(call.name.asSent) ??
                  (throw FormatException(
                    'turn $i calls ${call.name.asSent}, which Claude Code '
                    'could not have offered',
                  )),
              input: call.input.object,
            ),
          );
        }
        calledAt = i;
      case NamedToolsDefined():
        throw FormatException('turn $i: $namedToolsRefused');
    }
  }
  if (waiting.isNotEmpty) {
    throw FormatException(
      turns.last is AgentCalledTools
          ? 'the request ends with the agent calling tools'
          : 'calls of turn $calledAt are left unanswered: '
                '${waiting.join(' ')}',
    );
  }
  if (agent.isNotEmpty) {
    throw const FormatException('the request ends with the agent\'s turn');
  }
  endSaid();
  return messages;
}

/// [id] as the runner's call id. Both keep the same rule, so this fails
/// only if one of them changes it.
runner.ToolCallId _callId(ToolCallId id, int turn) =>
    runner.ToolCallId.parse(id.value) ??
    (throw FormatException('turn $turn: call id $id is unreadable'));

/// The text block after a message's last tool result. Claude Code follows
/// the last message, the one being answered, with a system note (tokens
/// left, the date). On the next step that message is no longer last and
/// has no note after it. Without this block that difference would land in
/// the tool result's own bytes, and the prompt cache would stop there.
const endOfToolResultsLine = '[end of tool results]';

/// The first line of every tool result the model reads, written by the
/// driver alone, so text from outside never comes first: a fetched page
/// that says "refused" can't pass for the airlock refusing. The same lines
/// as chat_gpt_driver's, so a model reads results the same way whichever
/// driver serves it.
const ranLine = '[tool ran]';
const failedLine = '[tool failed]';
const refusedLine = '[refused by the airlock: nothing ran]';

/// [result] as the text of a `tool_result`.
String toolResultText(ToolResult result) => switch (result) {
  ToolRan(:final text) => '$ranLine\n$text',
  ToolFailed(:final text) => '$failedLine\n$text',
  ToolRefused(:final why) => '$refusedLine\n$why',
};

import 'package:claude_code_as_model/claude_code_as_model.dart' as claude_code;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';

/// Why a request offering tools by name alone is refused: this driver
/// offers every tool in full, so it has no way to hold one back.
const namedToolsRefused = 'this driver offers no tool by name alone';

/// [tool] as claude_code_as_model offers it, or a [FormatException] when its
/// name is longer than Claude Code can offer.
claude_code.OfferedTool offeredToolOf(
  OfferedTool tool,
) => claude_code.OfferedTool(
  name:
      claude_code.ToolName.parse(tool.name.value) ??
      (throw FormatException(
        'tool ${tool.name} is longer than the ${claude_code.longestToolName} '
        'characters Claude Code can offer',
      )),
  description: tool.description,
  inputSchema: tool.inputSchema,
);

/// [items] as the messages Claude Code is handed, oldest first, each item
/// a block of its own, items of one side in a row one message. The last is
/// the person's or the tools' and is the one the model answers.
///
/// A tool call and its result are real `tool_use` and `tool_result`
/// blocks, so no item's text can pass for a call, a result or another item.
///
/// A [FormatException] names the item that breaks a rule the Messages API
/// holds a conversation to: it ends on the user's side; every call is
/// answered once, by the items straight after it, and those answers come
/// before anything the person says there. An item carrying a continuation
/// is refused too: this driver never makes one, so it would be another
/// provider's, which the model here can't read. So is a call to a tool
/// whose name Claude Code could not have offered.
List<claude_code.ClaudeMessage> messagesOf(List<ModelInputItem> items) {
  if (items.isEmpty) throw const FormatException('no items');
  final messages = <claude_code.ClaudeMessage>[];
  var said = <claude_code.UserBlock>[];
  var agent = <claude_code.AssistantBlock>[];
  void endSaid() {
    if (said.isEmpty) return;
    messages.add(
      claude_code.UserMessage([
        ...said,
        if (said.last is claude_code.ToolResultBlock)
          const claude_code.TextBlock(endOfToolResultsLine),
      ]),
    );
    said = [];
  }

  void endAgent() {
    if (agent.isEmpty) return;
    messages.add(claude_code.AssistantMessage(agent));
    agent = [];
  }

  void addSaid(claude_code.UserBlock block) {
    endAgent();
    said.add(block);
  }

  void addAgent(claude_code.AssistantBlock block) {
    endSaid();
    agent.add(block);
  }

  // The calls of the last agent item still waiting for an answer, and the
  // index of that item.
  final waiting = <ToolCallId>{};
  var calledAt = -1;
  for (final (i, item) in items.indexed) {
    switch (item) {
      case UserSaid(:final text):
        if (waiting.isNotEmpty) {
          throw FormatException(
            'item $i: the person speaks before every call of item '
            '$calledAt is answered',
          );
        }
        addSaid(claude_code.TextBlock(text));
      case ToolAnswered(:final callId, :final result):
        if (!waiting.remove(callId)) {
          throw FormatException(
            'item $i answers $callId, which no call before it waits on',
          );
        }
        addSaid(
          claude_code.ToolResultBlock(
            toolUseId: _callId(callId, i),
            text: toolResultText(result),
            images: toolResultImages(result, i),
            isError: result is! ToolRan,
          ),
        );
      case AgentSaid() || AgentCalledTools() when waiting.isNotEmpty:
        throw FormatException(
          'item $i: the agent speaks before every call of item $calledAt '
          'is answered',
        );
      case AgentSaid(:final text):
        if (text.isEmpty) throw FormatException('item $i says nothing');
        addAgent(claude_code.TextBlock(text));
      case AgentCalledTools(:final text, :final calls, :final continuation):
        if (continuation != null) {
          throw FormatException(
            'item $i carries a continuation this driver did not make',
          );
        }
        if (text.isNotEmpty) addAgent(claude_code.TextBlock(text));
        for (final call in calls) {
          if (!waiting.add(call.id)) {
            throw FormatException('item $i calls ${call.id} twice');
          }
          addAgent(
            claude_code.ToolUseBlock(
              id: _callId(call.id, i),
              name:
                  claude_code.ToolName.parse(call.name.asSent) ??
                  (throw FormatException(
                    'item $i calls ${call.name.asSent}, which Claude Code '
                    'could not have offered',
                  )),
              input: call.input.object,
            ),
          );
        }
        calledAt = i;
      case NamedToolsDefined():
        throw FormatException('item $i: $namedToolsRefused');
    }
  }
  if (waiting.isNotEmpty) {
    throw FormatException(
      items.last is AgentCalledTools
          ? 'the request ends with the agent calling tools'
          : 'calls of item $calledAt are left unanswered: '
                '${waiting.join(' ')}',
    );
  }
  if (agent.isNotEmpty) {
    throw const FormatException('the request ends with the agent\'s item');
  }
  endSaid();
  return messages;
}

/// [id] as claude_code_as_model's call id. Both keep the same rule, so this
/// fails only if one of them changes it.
claude_code.ToolCallId _callId(ToolCallId id, int item) =>
    claude_code.ToolCallId.parse(id.value) ??
    (throw FormatException('item $item: call id $id is unreadable'));

/// The text block after a message's last tool result. Claude Code follows
/// the last message, the one being answered, with a system note (tokens
/// left, the date). On the next step that message is no longer last and
/// has no note after it. Without this block that difference would land in
/// the tool result's own bytes, and the prompt cache would stop there.
const endOfToolResultsLine = '[end of tool results]';

/// The first line of every tool result the model reads, written by the
/// driver alone, so text from outside never comes first: a fetched page
/// that says "refused" can't pass for the flight director refusing. The same
/// lines as chat_gpt_driver's, so a model reads results the same way
/// whichever driver serves it.
const ranLine = '[tool ran]';
const failedLine = '[tool failed]';
const refusedLine = '[refused by the flight director: nothing ran]';

/// [result] as the text of a `tool_result`. A withheld image's placeholder
/// follows the text, one a line in the images' order; a shown image goes
/// beside it ([toolResultImages]).
String toolResultText(ToolResult result) => switch (result) {
  ToolRan(:final text, :final images) => [
    '$ranLine\n$text',
    for (final image in images)
      if (image case final WithheldImage withheld) withheld.placeholder,
  ].join('\n'),
  ToolFailed(:final text) => '$failedLine\n$text',
  ToolRefused(:final why) => '$refusedLine\n$why',
};

/// The shown images [result] answered with, in order, as Claude Code takes
/// them: none for a failed or refused tool, and none for a withheld image,
/// whose placeholder is in the text. Both packages read an image the same
/// way (its format from its first bytes, its canonical base64), so one that
/// doesn't carry over is a [FormatException] naming [item].
List<claude_code.ToolResultImage> toolResultImages(
  ToolResult result,
  int item,
) => switch (result) {
  ToolRan(:final images) => [
    for (final (n, image) in images.indexed)
      if (image case final ToolImage shown)
        claude_code.ToolResultImage.fromBase64(shown.base64Text) ??
            (throw FormatException(
              'item $item: image $n is not one Claude Code can take',
            )),
  ],
  ToolFailed() || ToolRefused() => const [],
};

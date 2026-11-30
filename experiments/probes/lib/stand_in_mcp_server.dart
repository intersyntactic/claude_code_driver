/// The SDK-type MCP server `standin` that a probe answers itself, over
/// Claude Code's stdin and stdout, the way the driver answers its own.
library;

/// The `--mcp-config` that names [standInServerName] as an SDK server:
/// Claude Code sends its MCP messages to this program as control requests.
const standInServerName = 'standin';
const standInMcpConfig =
    '{"mcpServers":{"$standInServerName":{"type":"sdk","name":"$standInServerName"}}}';

/// The MCP methods a stand-in answers; any other gets an empty result.
enum McpMethod {
  initialize('initialize'),
  toolsList('tools/list'),
  toolsCall('tools/call');

  const McpMethod(this.wire);

  final String wire;

  static McpMethod? parse(Object? raw) => _byWire[raw];

  static final _byWire = {for (final m in values) m.wire: m};
}

/// A tool as `tools/list` describes it.
typedef ListedTool = Map<String, Object?>;

/// A tool offered under [name] whose one string field is [field].
ListedTool listedTool(String name, {String field = 'url'}) => {
  'name': name,
  'description': 'Stand-in for $name.',
  'inputSchema': {
    'type': 'object',
    'properties': {
      field: {'type': 'string'},
    },
  },
};

/// The result for one MCP [message]: [tools] for `tools/list`, and for
/// `tools/call` an error saying nothing ran.
Map<String, Object?> standInAnswer(
  Map<String, Object?> message,
  List<Object?> tools,
) => switch (McpMethod.parse(message['method'])) {
  McpMethod.initialize => {
    if (message['params'] case {'protocolVersion': final Object version})
      'protocolVersion': version,
    'capabilities': {'tools': <String, Object?>{}},
    'serverInfo': {'name': standInServerName, 'version': '0.0.1'},
  },
  McpMethod.toolsList => {'tools': tools},
  McpMethod.toolsCall => {
    'content': [
      {'type': 'text', 'text': 'not run: this driver never runs tools'},
    ],
    'isError': true,
  },
  null => <String, Object?>{},
};

/// The stand-in telling claude its tool list changed: the MCP notification,
/// carried the way claude carries the stand-in's other MCP messages.
const toolsListChanged = {
  'type': 'control_request',
  'request_id': 'tools_changed_1',
  'request': {
    'subtype': 'mcp_message',
    'server_name': standInServerName,
    'message': {
      'jsonrpc': '2.0',
      'method': 'notifications/tools/list_changed',
    },
  },
};

/// The control response that answers [event] when it is an MCP message for
/// the stand-in, or null when it is anything else.
Map<String, Object?>? controlResponseFor(Object? event, List<Object?> tools) {
  if (event case {
    'type': 'control_request',
    'request_id': final String id,
    'request': {
      'subtype': 'mcp_message',
      'message': final Map<String, Object?> message,
    },
  }) {
    return {
      'type': 'control_response',
      'response': {
        'subtype': 'success',
        'request_id': id,
        'response': {
          'mcp_response': {
            'jsonrpc': '2.0',
            'id': message['id'] ?? 0,
            'result': standInAnswer(message, tools),
          },
        },
      },
    };
  }
  return null;
}

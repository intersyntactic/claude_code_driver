import 'dart:io';

/// The environment switches the probes read. A switch is on when its
/// variable is set to 1.
enum ProbeSwitch {
  /// Claude Code 2.1.112, which has no `--restricted` or `--safe-mode`.
  old('OLD'),

  /// Wait for each `shouldQuery: false` line's acknowledgement before
  /// writing the next.
  step('STEP'),

  /// Ask `mcp_status` before the first message.
  status('STATUS'),

  /// Answer permission prompts on stdio (`--permission-prompt-tool stdio`).
  permissionPrompts('PERM'),

  /// Set `ENABLE_TOOL_SEARCH=false`.
  noToolSearch('NOSEARCH'),

  /// Pad each tool answer to a few thousand tokens.
  big('BIG');

  const ProbeSwitch(this.variable);

  final String variable;

  bool get isOn => int.tryParse(Platform.environment[variable] ?? '') == 1;
}

# duplicate_key_tool_input

This tests the driver, not Claude Code. Decoding a tool call's input and encoding it again silently kept the last of two values for a repeated key. `t2.log` is the new test failing on the old driver, on 28 Nov 2026. Experiment 35 in [experimental-results.md](../experimental-results.md). Fixed in https://github.com/intersyntactic/claude_code_driver/pull/33.

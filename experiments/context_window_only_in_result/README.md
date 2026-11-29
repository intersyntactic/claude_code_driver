# context_window_only_in_result

Claude Code reports the model's context window only in the final `result` event, under `modelUsage[model].contextWindow`, never in `init` or `message_start`. It's 200,000 for claude-haiku-4-5 and 1,000,000 for Haiku 5.5. Seen on 25 Nov 2026, Claude Code 2.1.326. Experiment 32 in [experimental-results.md](../experimental-results.md).

- `neg.log` is the driver's new test failing with the change taken out. The change makes the driver remember the window per seat and model, in https://github.com/intersyntactic/claude_code_driver/pull/31.
- The run that showed where the window appears used a personal Claude config, so it isn't kept here.

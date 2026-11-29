# cross_version_socket_roundtrip

This tests the driver, not Claude Code. On 18 Nov 2026, a client built at https://github.com/intersyntactic/claude_code_driver/commit/c8c9ae1 talked to the service built at https://github.com/intersyntactic/claude_code_driver/commit/b2f844c, with a fake model. Requests and replies round-tripped exactly, including CRLF, NUL, non-ASCII and refusals. Experiment 7 in [experimental-results.md](../experimental-results.md).

The two programs were written against `package:is_claude_code_driver/service.dart` and `is_effects`, both gone since 0.6.0 and 0.12.0. They build only at those commits, so the package's analysis skips this folder. The output is lost.

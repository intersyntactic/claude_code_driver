# claude_code_driver_probes

The probe program for the experiments that test this driver. The package is never published. Run it from this folder with `dart run bin/tool_loop_through_driver.dart`.

| program | what it does |
|---|---|
| `tool_loop_through_driver.dart` | A whole tool loop through the driver against the real model (experiment 31). It needs a seat's setup token in T, and takes `ROUNDS=n` and `BIG=1`. |

`lib/probe_switches.dart` reads the on/off switches: OLD, STEP, STATUS, PERM, NOSEARCH and BIG, each on when set to 1.

The probes for experiments on Claude Code itself (the stand-in API, request capture, scenario replay and the rest) are in [claude_code_runner's experiments/probes](https://github.com/enspyrco/claude_code_runner/tree/main/experiments/probes).

# real_tool_loop_through_driver

This runs a whole tool loop through the driver against the real model. The model proposes `fetch_page`, then `read_note("zebra")`, then gives the right answer. Run with Claude Code 2.1.326 and Haiku 5.5. Experiment 31 in [experimental-results.md](../experimental-results.md).

The probe is [`../probes/bin/tool_loop_through_driver.dart`](../probes/bin/tool_loop_through_driver.dart). It needs a seat's setup token in T, and takes `ROUNDS=n` and `BIG=1`.

| files | what they are |
|---|---|
| `loop2.log` | 27 Nov, ROUNDS=2. Round 1 read 527, 527 and 950 from the cache; round 2 read 893, 989 and 1080 and newly cached nothing |
| `loop_2026-11-28_weekly_limit.log` | 28 Nov, driver 0.12.0. It stopped at step 1: the seat had hit its weekly limit |
| `loop_2026-11-30_baseline.log` | 30 Nov, driver 0.12.0, ROUNDS=2. The 27 Nov numbers again: round 1 step 2 reads only 527 |

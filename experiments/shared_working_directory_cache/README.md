# shared_working_directory_cache

This explains why a second cold call missed the prompt cache. Claude Code's environment note names the working folder, so a new folder for each call changes the request near its start. Run on 25 Nov 2026, Claude Code 2.1.326. Experiment 28 in [experimental-results.md](../experimental-results.md).

| files | what they are | result |
|---|---|---|
| `cache1.json`, `cache2.json` | the two scenarios | |
| `c1.jsonl`, `c2.jsonl` | real API, a folder per call | 36,021 and 36,037 newly cached, 0 read |
| `cw1.*`, `cw2.*` | real API, one shared working folder | the second read 36,018, newly cached 56 |
| `rw1.*`, `rw2.*` | a repeat of `cw` | the same |
| `fc1.jsonl`, `fc2.jsonl`, `api_cache1.log`, `api_cache2.log` | the stand-in API | |
| `body1.json`, `body2.json`, `m1`, `m2` | two stand-in request bodies, and their messages | they differ near the start only in "Primary working directory" |

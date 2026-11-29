#!/bin/sh
ANTHROPIC_BASE_URL=http://127.0.0.1:18551 exec /opt/homebrew/bin/claude "$@" --settings '{"totalTokensReminder":"off"}'

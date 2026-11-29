#!/bin/sh
exec /opt/homebrew/bin/claude "$@" --settings '{"totalTokensReminder":"off"}'

#!/bin/sh
# Prints the first unpaused Orca bot whose specialty builds, or nothing.
orca bot list --json 2>/dev/null |
  jq -r '[.result.bots[]? | select((.paused | not) and (.specialty | test("\\bbuild"; "i")))][0].name // empty' 2>/dev/null

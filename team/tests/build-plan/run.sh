#!/bin/sh
# Offline control-flow test for the build-plan workflow script: stubbed agents, no API, no network.
set -u
here=$(cd "$(dirname "$0")" && pwd)
exec node "$here/harness.mjs"

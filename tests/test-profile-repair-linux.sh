#!/usr/bin/env bash
# test-profile-repair.sh as the Linux CLI: uv's Python, fnm's Node and the systemd unit. A test of its
# own, because the platform is chosen when the harness is sourced, and so that the two run side by side.
BENCHBAR_TEST_PLATFORM=linux exec bash "$(dirname "${BASH_SOURCE[0]}")/test-profile-repair.sh"

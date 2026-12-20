#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
exec ./Slipcrest.x86_64 --fullscreen "$@"

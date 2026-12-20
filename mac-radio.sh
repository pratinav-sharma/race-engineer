#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -f "$tmp/apex-radio"; rmdir "$tmp"' EXIT
cc -std=c17 -O2 -Wall -Wextra Race.c receiver.c -o "$tmp/apex-radio"
"$tmp/apex-radio" "$@"

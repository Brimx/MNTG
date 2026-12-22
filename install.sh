#!/bin/bash
set -euo pipefail
root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)
exec /usr/bin/python3 "$root/bin/mntg" install --source "$root" "$@"

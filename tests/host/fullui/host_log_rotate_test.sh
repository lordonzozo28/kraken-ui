#!/bin/bash
# builds tests/host/fullui/host_log_rotate_test.c against the rotation code as it is in host/host64.c (cut out between its markers)
set -eu
cd "$(dirname "$0")/../../.."
T=$(mktemp -d)
awk '/^\/\* \(r17m\) the host log \(host64.log\)/{on=1} on{print} on&&/^#else$/{exit}' host/host64.c | sed '$d' \
  | grep -v '^#define HOST_LOG_CAP' > "$T/host_log_rotate_part.c"   # (the test sets its own, 64 KB)
echo '#endif' >> "$T/host_log_rotate_part.c"
sed -i '' 's/% 300)/% 1)/' "$T/host_log_rotate_part.c"   # (every call in the test)
cc -std=c11 -D_DARWIN_C_SOURCE -I "$T" -o "$T/t" tests/host/fullui/host_log_rotate_test.c -lpthread
"$T/t"; rc=$?
rm -rf "$T"; exit $rc

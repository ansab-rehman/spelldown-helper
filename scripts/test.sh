#!/bin/sh
# Runs the tests. With only the Command Line Tools, Swift Testing is not on the
# search path (plain `swift test` builds but runs nothing), so add it here.
# Usage: scripts/test.sh [--filter Name]
cd "$(dirname "$0")/.." || exit 1
D=/Library/Developer/CommandLineTools/Library/Developer
if [ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ] && [ -d "$D/Frameworks/Testing.framework" ]; then
    exec swift test \
        -Xswiftc -F -Xswiftc "$D/Frameworks" \
        -Xlinker -F -Xlinker "$D/Frameworks" \
        -Xlinker -rpath -Xlinker "$D/Frameworks" \
        -Xlinker -rpath -Xlinker "$D/usr/lib" "$@"
fi
exec swift test "$@"

#!/bin/sh
# Xcode 없이 Command Line Tools만 있으면 swift test가 Testing 매크로를 찾지 못해서 경로를 알려 준다.
set -eu
cd "$(dirname "$0")"
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$plugins" ]; then
    exec swift test -Xswiftc -plugin-path -Xswiftc "$plugins"
fi
exec swift test

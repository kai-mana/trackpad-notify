#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc Sources/DeliveryStore.swift Tests/DeliveryStoreTests.swift -o build/DeliveryStoreTests
build/DeliveryStoreTests
swiftc Sources/Zulip.swift Tests/ZulipTests.swift -o build/ZulipTests
build/ZulipTests "$@"
swiftc Sources/HapticPattern.swift Sources/TapQueue.swift Tests/TapQueueTests.swift -o build/TapQueueTests
build/TapQueueTests
swiftc Sources/HapticPattern.swift Sources/TapQueue.swift Sources/ContactFrames.swift Tests/TouchReplayTests.swift -o build/TouchReplayTests
build/TouchReplayTests
swiftc Sources/HapticPattern.swift Sources/TapQueue.swift Tests/IndependentSpacingTests.swift -o build/IndependentSpacingTests
build/IndependentSpacingTests
swiftc Sources/HapticPattern.swift Sources/TapQueue.swift Tests/NotificationRoutingTests.swift -o build/NotificationRoutingTests
build/NotificationRoutingTests
swiftc Sources/HapticPattern.swift Sources/TapQueue.swift Tests/PatternTests.swift -o build/PatternTests
build/PatternTests
swiftc Sources/DeliveryStore.swift Sources/CodexEvents.swift Tests/CodexEventsTests.swift -o build/CodexEventsTests
build/CodexEventsTests

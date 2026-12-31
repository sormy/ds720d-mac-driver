import Foundation
import Testing
import os

@testable import DS720D

private func presence(_ states: [Bool]) -> (ScannerPresence, OSAllocatedUnfairLock<[Bool]>) {
    let remaining = OSAllocatedUnfairLock(initialState: states)
    let presence = ScannerPresence(checkInterval: .milliseconds(1)) {
        remaining.withLock { $0.isEmpty ? false : $0.removeFirst() }
    }
    return (presence, remaining)
}

@Test func connectionIsNoticed() async throws {
    let (presence, remaining) = presence([false, false, true, true])
    try await presence.waitUntilConnected()
    #expect(remaining.withLock { $0 } == [true])
}

@Test func briefResetIsNotAnUnplug() async throws {
    let reset = [true, false, false, true]
    let (presence, remaining) = presence(reset + [false, false, false, true])
    try await presence.waitUntilUnplugged()
    #expect(remaining.withLock { $0 } == [true])
}

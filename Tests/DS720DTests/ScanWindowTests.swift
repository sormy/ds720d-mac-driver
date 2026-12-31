import Foundation
import Testing

@testable import DS720D

private func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined()
}

/// Recorded from the vendor driver, except that it stops at 14 inches.
@Test(arguments: [
    (
        ScanWindow(lineResolution: .standard, isDuplex: false),
        "24000000000000004f0000000000000000470000012c012c000000000000000000002880000096008080800018000003"
            + "00000000000000000000ff1de0ff001e6025801000006400640064000000000b010000000000000000"
    ),
    (
        ScanWindow(lineResolution: .fine, isDuplex: false),
        "24000000000000004f0000000000000000470000012c0258000000000000000000002880000096008080800018000003"
            + "00000000000000000000ff1de0ff001e604b001000006400640064000000000b010000000000000000"
    ),
    (
        ScanWindow(lineResolution: .standard, isDuplex: true),
        "24000000000000004f0000000000000000470000012c012c00000000000000000000288000004b008080800018000003"
            + "00000000000000000000ff1de0ff001e6025901000006400640064100000000b010000000000000000"
    ),
])
func windowMatchesVendorDriver(window: ScanWindow, expected: String) {
    let commands = ScannerCommand.prepareScan(window).map { hex($0.bytes) }
    #expect(commands[0] == "2a0095000000000002000000")
    #expect(commands[2] == "2a008300000000001200040000000000000004000000000000000400")
    #expect(commands[3] == expected)
    #expect(hex(ScannerCommand.readImage.bytes) == "280000000a0d1feae000")
    #expect(hex(ScannerCommand.startScan.bytes) == "1b000000008000000000")
}

@Test func duplexBlocksAreSplitAndRearIsMirrored() {
    let line = { (first: UInt8, last: UInt8) in
        Data([first]) + Data(count: 2554) + Data([last]) + Data(count: 36)
    }
    let block = { (line: Data) in (0..<240).reduce(into: Data()) { data, _ in data += line } }
    let front = block(line(1, 2))
    let rear = block(line(3, 4))
    let pages = ScanWindow(lineResolution: .standard, isDuplex: true).pages(from: [front, rear, front, rear])
    #expect(pages.map(\.samples) == [front + front, block(line(4, 3)) + block(line(4, 3))])
}

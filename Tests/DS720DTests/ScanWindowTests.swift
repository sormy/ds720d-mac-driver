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

private func line(_ first: UInt8, _ last: UInt8) -> Data {
    Data([first]) + Data(count: RawStrip.sensorPixels - 2) + Data([last])
        + Data(count: RawStrip.pixelsPerLine - RawStrip.sensorPixels)
}

private func strip(_ planarLine: Data) -> Data {
    (0..<StripAssembler.linesPerStrip * RawStrip.channelCount).reduce(into: Data()) { data, _ in
        data += planarLine
    }
}

@Test(arguments: [100_000, 622_080, 1_000_000])
func duplexStripsAlternateAndRearIsMirrored(blockLength: Int) {
    let data = strip(line(1, 2)) + strip(line(3, 4)) + strip(line(1, 2)) + strip(line(3, 4))
    var assembler = StripAssembler(isDuplex: true)
    let strips = stride(from: 0, to: data.count, by: blockLength).flatMap {
        assembler.append(Data(data[$0..<min($0 + blockLength, data.count)]))
    }
    let front = RawStrip(side: .front, samples: strip(line(1, 2)))
    let rear = RawStrip(side: .rear, samples: strip(line(4, 3)))
    #expect(strips == [front, rear, front, rear])
    #expect(assembler.finish() == nil)
}

@Test func incompleteStripIsKeptAtTheEnd() {
    var assembler = StripAssembler(isDuplex: false)
    let wholeLines = Data(count: 3 * RawStrip.bytesPerLine)
    #expect(assembler.append(wholeLines + Data(count: 10)).isEmpty)
    #expect(assembler.finish() == RawStrip(side: .front, samples: wholeLines))
}

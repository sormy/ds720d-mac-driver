import DS720D
import Foundation
import Testing

@testable import ds720d_module

private func lines(_ levels: [UInt8]) -> Data {
    levels.reduce(into: Data()) { $0 += Data(repeating: $1, count: RawStrip.bytesPerLine) }
}

@Test(
    arguments: [
        (Resolution.small, [10, 20, 30, 50], [15, 40]),
        (.medium, [30, 60, 90, 0, 0, 30], [40, 80, 0, 20]),
        (.standard, [1, 2, 3], [1, 2, 3]), (.fine, [1, 2, 3], [1, 2, 3]),
    ] as [(Resolution, [UInt8], [UInt8])])
func linesAreAveragedAcrossStrips(resolution: Resolution, input: [UInt8], expected: [UInt8]) {
    var averager = LineAverager(resolution)
    let output = averager.average(lines([input[0]])) + averager.average(lines(Array(input.dropFirst())))
    #expect(output == lines(expected))
}

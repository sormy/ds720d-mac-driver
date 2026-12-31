import DS720D
import Foundation

/// Turns scanner lines into fewer rows. Works on groups of lines that make up whole rows, so strips leave no seams.
struct LineAverager {
    private let linesPerGroup: Int
    private let rowsPerGroup: Int
    private var pending = Data()

    init(_ resolution: Resolution) {
        linesPerGroup = (1...).first { $0 * resolution.rawValue % resolution.scanned.rawValue == 0 } ?? 1
        rowsPerGroup = resolution.rows(fromLines: linesPerGroup)
    }

    /// Lines that do not fill a group wait for the next call.
    mutating func average(_ lines: Data) -> Data {
        guard linesPerGroup != rowsPerGroup else { return lines }
        pending += lines
        let groupLength = linesPerGroup * RawStrip.bytesPerLine
        let groupCount = pending.count / groupLength
        let input = [UInt8](pending.prefix(groupCount * groupLength))
        pending = Data(pending.dropFirst(input.count))

        var output = [UInt8](repeating: 0, count: groupCount * rowsPerGroup * RawStrip.bytesPerLine)
        for row in 0..<groupCount * rowsPerGroup {
            let sources = sources(ofRow: row)
            for sample in 0..<RawStrip.bytesPerLine {
                var sum = 0
                for (line, weight) in sources {
                    sum += Int(input[line * RawStrip.bytesPerLine + sample]) * weight
                }
                output[row * RawStrip.bytesPerLine + sample] = UInt8(sum / linesPerGroup)
            }
        }
        return Data(output)
    }

    /// The lines under a row, weighted by how much of the row they cover.
    private func sources(ofRow row: Int) -> [(line: Int, weight: Int)] {
        let start = row * linesPerGroup
        let end = start + linesPerGroup
        return (start / rowsPerGroup...(end - 1) / rowsPerGroup).map { line in
            (line, min(end, (line + 1) * rowsPerGroup) - max(start, line * rowsPerGroup))
        }
    }
}

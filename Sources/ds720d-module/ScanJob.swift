import DS720D
import Foundation

/// Feeds one sheet and delivers its pages. The front is passed on while it is scanned, the rear after it.
struct ScanJob {
    enum Failure: Error {
        case emptyPage
    }

    let settings: ScanSettings
    let client: ScanClient

    func run(on scanner: DocumentScanner) throws {
        let window = ScanWindow(lineResolution: settings.resolution.scanned, isDuplex: settings.isDuplex)
        var front = StripRenderer(settings: settings, side: .front)
        var rear = StripRenderer(settings: settings, side: .rear)
        var frontRows = Data()
        var rearRows = Data()
        var isCancelled = false

        try scanner.scan(window) { strip in
            switch strip.side {
            case .front:
                let rows = try front.render(strip)
                isCancelled = !deliver(rows, after: frontRows.count)
                frontRows += rows
            case .rear:
                rearRows += try rear.render(strip)
            }
            return !isCancelled
        }
        guard !isCancelled else { return client.confirmCancellation() }
        guard !frontRows.isEmpty else { throw Failure.emptyPage }

        try finishPage(.front, frontRows, front.paperPixels)
        if settings.isDuplex, !rearRows.isEmpty {
            guard deliver(rearRows, after: 0) else { return client.confirmCancellation() }
            try finishPage(.rear, rearRows, rear.paperPixels)
        }
        client.finishScan()
    }

    /// Returns false when the user cancelled.
    private func deliver(_ rows: Data, after deliveredByteCount: Int) -> Bool {
        guard !rows.isEmpty else { return true }
        let maxRows = ScanWindow.maxLengthInInches * settings.resolution.rawValue
        let maxLines = settings.resolution.lines(fromRows: maxRows)
        return client.sendRows(
            rows, startingAt: deliveredByteCount / settings.bytesPerRow,
            of: settings.resolution.rows(fromLines: min(settings.lines.count, maxLines)), settings: settings)
    }

    private func finishPage(_ side: Side, _ rows: Data, _ paperPixels: Range<Int>) throws {
        switch settings.destination {
        case .file(let document):
            client.finishPage(
                savedAt: try document.write(
                    rows, showing: paperPixels, of: side, settings: settings))
        case .strips:
            client.finishPage(savedAt: nil)
        }
    }
}

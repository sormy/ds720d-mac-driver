import Foundation

/// Answers eSCL requests for a sheet-fed scanner. One job covers one sheet.
actor ScanService {
    private struct Job {
        let request: ScanRequest
        var remainingPages: [PageImage]?
        var pagesDelivered = 0
        var lastUsed = ContinuousClock.now

        func status(id: String, uri: String) -> JobStatus {
            let pagesWaiting = remainingPages?.count ?? 1
            return JobStatus(
                uri: uri, id: id, state: pagesWaiting == 0 ? .completed : .processing,
                pagesDelivered: pagesDelivered, pagesWaiting: pagesWaiting)
        }
    }

    private static let root = "/eSCL"
    private static let jobsPath = root + "/ScanJobs"

    private let scanner: ScannerDescription
    private let feeder: any DocumentFeeder
    private var jobs: [String: Job] = [:]
    private let abandonedJobLifetime: Duration
    private var isScanning = false
    private var lastFeederState = FeederState.empty

    init(
        scanner: ScannerDescription, feeder: any DocumentFeeder,
        abandonedJobLifetime: Duration = .seconds(60)
    ) {
        self.abandonedJobLifetime = abandonedJobLifetime
        self.scanner = scanner
        self.feeder = feeder
    }

    func respond(to request: HTTPRequest) async -> HTTPResponse {
        let path = request.path.split(separator: "/").map(String.init)
        do {
            switch (request.method, path.count) {
            case ("GET", 2) where request.path == Self.root + "/ScannerCapabilities":
                return .xml(scanner.capabilitiesXML)
            case ("GET", 2) where request.path == Self.root + "/ScannerStatus":
                return .xml(await status())
            case ("POST", 2) where request.path == Self.jobsPath:
                return try await createJob(request.body)
            case ("GET", 4) where path[1] == "ScanJobs" && path[3] == "NextDocument":
                return try await nextDocument(of: path[2])
            case ("DELETE", 3) where path[1] == "ScanJobs":
                return HTTPResponse(status: jobs.removeValue(forKey: path[2]) == nil ? .notFound : .ok)
            default:
                return HTTPResponse(status: .notFound)
            }
        } catch {
            return HTTPResponse(status: .internalError, body: Data(String(describing: error).utf8))
        }
    }

    private static func uri(ofJob id: String) -> String {
        "\(jobsPath)/\(id)"
    }

    private func status() async -> String {
        var isReachable = true
        if !isScanning {
            removeAbandonedJobs()
            do {
                lastFeederState = try await feeder.state()
            } catch {
                isReachable = false
            }
        }
        let jobs = jobs.map { $1.status(id: $0, uri: Self.uri(ofJob: $0)) }
        let isBusy = jobs.contains { $0.state == .processing }
        let isReady = isReachable && [.empty, .loaded].contains(lastFeederState)
        let state: ScannerState = !isReady ? .stopped : isBusy ? .processing : .idle
        return statusXML(state, feeder: lastFeederState, jobs: jobs)
    }

    /// An app that quits mid-job never deletes it, which would leave the scanner busy forever.
    private func removeAbandonedJobs() {
        jobs = jobs.filter { $1.lastUsed.duration(to: .now) < abandonedJobLifetime }
    }

    private func createJob(_ body: Data) async throws -> HTTPResponse {
        guard let request = try? ScanRequest(xml: body, scanner: scanner) else {
            return HTTPResponse(status: .badRequest)
        }
        guard !isScanning else { return HTTPResponse(status: .unavailable) }
        guard try await feeder.state() == .loaded else { return HTTPResponse(status: .conflict) }
        let id = UUID().uuidString.lowercased()
        jobs[id] = Job(request: request)
        return HTTPResponse(status: .created, headers: ["Location": Self.uri(ofJob: id)])
    }

    private func nextDocument(of id: String) async throws -> HTTPResponse {
        guard let job = jobs[id] else { return HTTPResponse(status: .notFound) }
        var pages: [PageImage]
        if let remaining = job.remainingPages {
            pages = remaining
        } else {
            guard !isScanning else { return HTTPResponse(status: .unavailable) }
            isScanning = true
            defer { isScanning = false }
            do {
                pages = try await feeder.scanSheet(job.request.settings)
            } catch {
                jobs[id] = nil
                throw error
            }
        }
        guard !pages.isEmpty else {
            jobs[id] = nil
            return HTTPResponse(status: .notFound)
        }
        let page = pages.removeFirst()
        jobs[id]?.remainingPages = pages
        jobs[id]?.pagesDelivered += 1
        jobs[id]?.lastUsed = .now
        return HTTPResponse(
            status: .ok, headers: ["Content-Type": job.request.format.rawValue],
            body: try job.request.format.encode(page))
    }
}

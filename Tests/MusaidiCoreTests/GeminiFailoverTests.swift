import Foundation
import Testing
@testable import MusaidiCore

// All requests stay inside URLProtocol; no credentials, network, or simulator required.
private final class GeminiStub: URLProtocol, @unchecked Sendable {
    enum Reply { case http(Int, Data), failure(URLError.Code), stall }
    private static let lock = NSLock()
    private static var replies: [Reply] = []
    private static var requests: [URLRequest] = []
    private static var events: [String] = []
    private var stalled = false

    static func reset(_ replies: [Reply]) {
        lock.lock(); defer { lock.unlock() }
        self.replies = replies; requests = []; events = []
    }
    static func snapshot() -> (requests: [URLRequest], events: [String]) {
        lock.lock(); defer { lock.unlock() }
        return (requests, events)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        // URLSession converts POST bodies to streams before invoking URLProtocol.
        var recorded = request
        if recorded.httpBody == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var body = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                body.append(contentsOf: buffer.prefix(count))
            }
            recorded.httpBody = body
        }
        Self.lock.lock()
        Self.requests.append(recorded)
        Self.events.append("start:" + (request.value(forHTTPHeaderField: "x-goog-api-key") ?? ""))
        let reply = Self.replies.isEmpty ? .failure(.badURL) : Self.replies.removeFirst()
        if case .stall = reply { stalled = true }
        Self.lock.unlock()
        switch reply {
        case .http(let status, let data):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code): client?.urlProtocol(self, didFailWithError: URLError(code))
        case .stall: break
        }
    }
    override func stopLoading() {
        Self.lock.lock(); defer { Self.lock.unlock() }
        if stalled {
            Self.events.append("cancel:" + (request.value(forHTTPHeaderField: "x-goog-api-key") ?? ""))
            stalled = false
        }
    }
}

@Suite(.serialized) @MainActor struct GeminiFailoverTests {
    private let input = CaptureInput(text: "فكرة لمشروع لمسة", audio: nil,
                                     capturedAt: Date(timeIntervalSince1970: 1_800_000_000), timeZoneID: "Asia/Riyadh")
    private func envelope(question: String? = nil, confidence: Double = 0.99) throws -> Data {
        let proposal = Proposal(transcript: "فكرة", type: .idea, title: "فكرة", project: "لمسة",
                                due: nil, confidence: confidence, question: question)
        return try envelope(text: String(decoding: JSONEncoder().encode(proposal), as: UTF8.self))
    }
    private func envelope(text: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["candidates": [["finishReason": "STOP", "content": ["parts": [["text": text]]]]]])
    }
    private func session(_ replies: [GeminiStub.Reply]) -> URLSession {
        GeminiStub.reset(replies)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [GeminiStub.self]
        return URLSession(configuration: config)
    }
    private func client(_ session: URLSession, keys: [String] = ["primary", "backup"], timeout: TimeInterval = 1) -> GeminiClient {
        GeminiClient(apiKeys: keys, model: "gemini-3.8-flash", session: session, attemptTimeout: timeout, fallbackDelay: 0)
    }
    private func sentKeys() -> [String] {
        GeminiStub.snapshot().requests.compactMap { $0.value(forHTTPHeaderField: "x-goog-api-key") }
    }
    private func waitForCancellation(of key: String) async throws {
        // On iOS the URLSession cancellation result can precede URLProtocol.stopLoading's callback.
        for _ in 0..<200 {
            if GeminiStub.snapshot().events.contains("cancel:" + key) { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("URLSession did not stop the stalled request")
    }

    @Test func primarySuccessUsesOneRequest() async throws {
        let session = session([.http(200, try envelope())]); defer { session.invalidateAndCancel() }
        let proposal = try await client(session).propose(input: input, projects: ["لمسة"])
        #expect(proposal.type == .idea)
        #expect(sentKeys() == ["primary"])
    }

    @Test(arguments: [401, 403, 408, 429, 500, 502, 503, 504])
    func temporaryOrKeyFailureUsesBackup(status: Int) async throws {
        let session = session([.http(status, Data()), .http(200, try envelope())])
        defer { session.invalidateAndCancel() }
        var progress: [Int] = []
        _ = try await client(session).propose(input: input, projects: ["لمسة"]) { attempt, total in
            progress.append(attempt); #expect(total == 2)
        }
        #expect(sentKeys() == ["primary", "backup"])
        #expect(progress == [1, 2])
        let requests = GeminiStub.snapshot().requests
        let first = try JSONSerialization.jsonObject(with: #require(requests[0].httpBody)) as! NSDictionary
        let second = try JSONSerialization.jsonObject(with: #require(requests[1].httpBody)) as! NSDictionary
        #expect(first == second) // Same recording, clock and projects on both attempts.
    }

    @Test func deadlineCancelsPrimaryBeforeBackup() async throws {
        let session = session([.stall, .http(200, try envelope())]); defer { session.invalidateAndCancel() }
        _ = try await client(session, timeout: 0.15).propose(input: input, projects: [])
        try await waitForCancellation(of: "primary")
        #expect(GeminiStub.snapshot().events == ["start:primary", "cancel:primary", "start:backup"])
    }

    @Test func bothTimeoutsAreBoundedAndRetryable() async throws {
        let session = session([.stall, .stall]); defer { session.invalidateAndCancel() }
        do {
            _ = try await client(session, timeout: 0.1).propose(input: input, projects: [])
            Issue.record("Timeouts must not produce a proposal")
        } catch let error as GeminiError {
            guard case .timedOut(let attempts) = error else { throw error }
            #expect(attempts == 2); #expect(error.retryable)
        }
        #expect(sentKeys() == ["primary", "backup"])
        try await waitForCancellation(of: "backup")
        #expect(GeminiStub.snapshot().events.last == "cancel:backup")
    }

    @Test func analyzeTimeoutsAreWrappedAsRetryableGeminiErrors() async throws {
        let session = session([.stall, .stall]); defer { session.invalidateAndCancel() }
        do {
            _ = try await client(session, timeout: 0.1).analyze(input: input, projects: [])
            Issue.record("Timeouts must not produce an analysis")
        } catch let error as GeminiError {
            guard case .timedOut(let attempts) = error else { throw error }
            #expect(attempts == 2); #expect(error.retryable)
        }
        #expect(sentKeys() == ["primary", "backup"])
    }

    @Test func exhaustedServiceFailuresStopAfterTwoRequests() async throws {
        let session = session([.http(503, Data()), .http(503, Data())]); defer { session.invalidateAndCancel() }
        do {
            _ = try await client(session).propose(input: input, projects: [])
            Issue.record("Service failure must not produce a proposal")
        } catch let error as GeminiError {
            guard case .http(503) = error else { throw error }
            #expect(error.retryable)
        }
        #expect(sentKeys() == ["primary", "backup"])
    }

    @Test(arguments: [400, 404, 501]) func permanentFailureDoesNotUseBackup(status: Int) async throws {
        let session = session([.http(status, Data())]); defer { session.invalidateAndCancel() }
        await #expect(throws: GeminiError.self) { _ = try await client(session).propose(input: input, projects: []) }
        #expect(sentKeys() == ["primary"])
    }

    @Test func offlineDoesNotWasteBackup() async throws {
        let session = session([.failure(.notConnectedToInternet)]); defer { session.invalidateAndCancel() }
        await #expect(throws: URLError.self) { _ = try await client(session).propose(input: input, projects: []) }
        #expect(sentKeys() == ["primary"])
    }

    @Test func cancellationStopsRequestWithoutFallback() async throws {
        let session = session([.stall]); defer { session.invalidateAndCancel() }
        let task = Task { try await client(session).propose(input: input, projects: []) }
        for _ in 0..<100 {
            if !GeminiStub.snapshot().requests.isEmpty { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(sentKeys() == ["primary"])
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        try await waitForCancellation(of: "primary")
        #expect(GeminiStub.snapshot().events == ["start:primary", "cancel:primary"])
    }

    @Test func semanticRejectionDoesNotSeekDifferentInterpretation() async throws {
        for data in [try envelope(question: Proposal.multipleMarker), try envelope(text: "{}"), Data("invalid".utf8)] {
            let session = session([.http(200, data)]); defer { session.invalidateAndCancel() }
            await #expect(throws: InputError.self) { _ = try await client(session).propose(input: input, projects: []) }
            #expect(sentKeys() == ["primary"])
        }
    }

    @Test func clarificationIsReturnedWithoutFallback() async throws {
        let session = session([.http(200, try envelope(question: "أي مشروع؟", confidence: 0.4))])
        defer { session.invalidateAndCancel() }
        let proposal = try await client(session).propose(input: input, projects: [])
        #expect(proposal.question == "أي مشروع؟")
        #expect(try !ProposalValidator.assess(proposal, projects: [], now: Date()).canSaveAutomatically)
        #expect(sentKeys() == ["primary"])
    }

    @Test func duplicateKeysAreNotRetriedAndBackupCanWorkAlone() async throws {
        let session = session([.http(503, Data())]); defer { session.invalidateAndCancel() }
        await #expect(throws: GeminiError.self) {
            _ = try await client(session, keys: [" primary ", "primary"]).propose(input: input, projects: [])
        }
        #expect(sentKeys() == ["primary"])
        GeminiStub.reset([.http(200, try envelope())])
        _ = try await client(session, keys: ["", "YOUR_GEMINI_API_KEY", " backup "]).propose(input: input, projects: [])
        #expect(sentKeys() == ["backup"])
    }

    @Test func analyzeAndClarifyReportAttemptsAcrossFailover() async throws {
        let session = session([.http(503, Data()), .http(200, try envelope())])
        defer { session.invalidateAndCancel() }
        var analyzeAttempts: [Int] = []
        let analyzed = try await client(session).analyze(input: input, projects: ["لمسة"]) { attempt, total in
            analyzeAttempts.append(attempt)
            #expect(total == 2)
        }
        #expect(analyzed.items.count == 1)
        #expect(analyzeAttempts == [1, 2])
        #expect(sentKeys() == ["primary", "backup"])

        GeminiStub.reset([.http(429, Data()), .http(200, try envelope())])
        var clarifyAttempts: [Int] = []
        let clarified = try await client(session).clarify(input: input, projects: ["لمسة"]) { attempt, total in
            clarifyAttempts.append(attempt)
            #expect(total == 2)
        }
        #expect(clarified.items.count == 1)
        #expect(clarifyAttempts == [1, 2])
    }
}

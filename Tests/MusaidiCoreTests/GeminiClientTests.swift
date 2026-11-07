import Foundation
import Testing
@testable import MusaidiCore

@Suite struct GeminiClientTests {
    @Test func testRequestIncludesOriginalClockTimeZoneProjectsAndAudio() throws {
        let captured = Date(timeIntervalSince1970: 1_800_000_000)
        let input = CaptureInput(text: nil, audio: Data([1, 2, 3]), capturedAt: captured, timeZoneID: "Asia/Riyadh")
        let request = try GeminiClient(apiKey: "test-key", model: "gemini-3.1-flash-lite")
            .makeRequest(input: input, projects: ["لمسة"], now: captured.addingTimeInterval(86_400))
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "test-key")
        #expect(request.url?.query == nil)
        #expect(request.url?.path == "/v1beta/models/gemini-3.1-flash-lite:generateContent")
        let body = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as! [String: Any]
        let system = body["systemInstruction"] as! [String: Any]
        let prompt = (system["parts"] as! [[String: String]])[0]["text"]!
        #expect(prompt.contains("Asia/Riyadh")); #expect(prompt.contains("لمسة"))
        #expect(prompt.contains("MULTIPLE_ITEMS")); #expect(prompt.contains("وقت التسجيل الأصلي"))
        let contents = body["contents"] as! [[String: Any]]
        let part = (contents[0]["parts"] as! [[String: Any]])[0]
        let audio = part["inlineData"] as! [String: String]
        #expect(audio["mimeType"] == "audio/wav"); #expect(audio["data"] == "AQID")
        let generation = body["generationConfig"] as! [String: Any]
        #expect(generation["responseMimeType"] as? String == "application/json")
        #expect((generation["thinkingConfig"] as? [String: String])?["thinkingLevel"] == "low")
    }
    @Test func testMissingKeyRejectedBeforeNetwork() {
        let input = CaptureInput(text: "نص", audio: nil, capturedAt: Date(), timeZoneID: "Asia/Riyadh")
        #expect(throws: InputError.missingKey) { try GeminiClient(apiKey: "YOUR_GEMINI_API_KEY", model: "gemini-2.5-flash")
            .makeRequest(input: input, projects: [], now: Date()) }
    }
    @Test func testTruncatedSafetyBlockedAndMultipleCandidatesRejected() throws {
        for response in [#"{"candidates":[{"finishReason":"MAX_TOKENS","content":{"parts":[{"text":"{}"}]}}]}"#,
                         #"{"candidates":[]}"#, #"{"promptFeedback":{"blockReason":"SAFETY"}}"#,
                         #"{"candidates":[{"finishReason":"STOP"},{"finishReason":"STOP"}]}"#] {
            #expect(throws: (any Error).self) { try GeminiClient.decodeResponse(Data(response.utf8)) }
        }
    }
    @Test func testThoughtPartsAreNotParsedAsProposal() throws {
        let proposal = Proposal(transcript: "فكرة", type: .idea, title: "فكرة", project: nil, due: nil, confidence: 0.99, question: nil)
        let json = String(decoding: try JSONEncoder().encode(proposal), as: UTF8.self)
        let response: [String: Any] = ["candidates": [["finishReason": "STOP", "content": ["parts": [
            ["text": "private reasoning", "thought": true], ["text": json]
        ]]]]]
        #expect(try GeminiClient.decodeResponse(JSONSerialization.data(withJSONObject: response)) == proposal)
    }
}

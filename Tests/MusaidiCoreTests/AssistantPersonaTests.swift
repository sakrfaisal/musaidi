import Foundation
import Testing
@testable import MusaidiCore

@Suite struct AssistantPersonaTests {

    @Test func testPersonaCasesAndIdentifiers() {
        #expect(AssistantPersona.allCases.count == 3)
        #expect(AssistantPersona.concise.rawValue == "concise")
        #expect(AssistantPersona.balanced.rawValue == "balanced")
        #expect(AssistantPersona.detailed.rawValue == "detailed")
        #expect(AssistantPersona.default == .balanced)
        #expect(AssistantPersona.storageKey == "assistantPersona")
    }

    @Test func testPersonaTitlesAndDescriptionsNotEmpty() {
        for persona in AssistantPersona.allCases {
            #expect(!persona.title.isEmpty)
            #expect(!persona.description.isEmpty)
            #expect(!persona.symbol.isEmpty)
            #expect(!persona.promptInstruction.isEmpty)
            #expect(persona.id == persona.rawValue)
        }
    }

    @Test func testPromptInstructionsAreDistinctAndDescriptive() {
        let concise = AssistantPersona.concise.promptInstruction
        let balanced = AssistantPersona.balanced.promptInstruction
        let detailed = AssistantPersona.detailed.promptInstruction

        #expect(concise.contains("موجز ومباشر"))
        #expect(balanced.contains("متوازن"))
        #expect(detailed.contains("مفصل وشامل"))

        #expect(concise != balanced)
        #expect(balanced != detailed)
        #expect(concise != detailed)
    }

    @Test func testGeminiClientInjectsPersonaInstruction() throws {
        let input = CaptureInput(text: "عقد الإيجار", audio: nil, capturedAt: Date(), timeZoneID: "Asia/Riyadh")
        let client = GeminiClient(apiKey: "dummy-key", model: "gemini-3.1-flash-lite")

        for persona in AssistantPersona.allCases {
            let request = try client.makeRequest(input: input, projects: [], persona: persona, now: Date())
            let body = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as! [String: Any]
            let system = body["systemInstruction"] as! [String: Any]
            let prompt = (system["parts"] as! [[String: String]])[0]["text"]!

            #expect(prompt.contains(persona.promptInstruction))
            #expect(prompt.contains("MULTIPLE_ITEMS"))
            #expect(prompt.contains("ISO8601"))
        }
    }

    @Test func testGeminiClientDefaultsToBalanced() throws {
        let input = CaptureInput(text: "فكرة", audio: nil, capturedAt: Date(), timeZoneID: "Asia/Riyadh")
        let client = GeminiClient(apiKey: "dummy-key", model: "gemini-3.1-flash-lite")
        let request = try client.makeRequest(input: input, projects: [], now: Date())

        let body = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as! [String: Any]
        let system = body["systemInstruction"] as! [String: Any]
        let prompt = (system["parts"] as! [[String: String]])[0]["text"]!

        #expect(prompt.contains(AssistantPersona.balanced.promptInstruction))
    }
}

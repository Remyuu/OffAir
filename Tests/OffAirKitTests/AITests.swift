import Foundation
import Testing
@testable import OffAirKit

// The two services, without the network: a transport that answers from memory stands in for it.
// What a request has to look like and how an answer arrives is taken from each service's documentation.

/// Answers every request with the same status and body, in pieces of a given size, and keeps what it was sent.
private final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [URLRequest] = []
    private let status: Int
    private let pieces: [Data]

    init(status: Int = 200, _ body: String, pieceSize: Int = 1 << 20) {
        self.status = status
        let bytes = Array(body.utf8)
        pieces = stride(from: 0, to: bytes.count, by: pieceSize).map { Data(bytes[$0..<min($0 + pieceSize, bytes.count)]) }
    }

    var requests: [URLRequest] { lock.withLock { sent } }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        lock.withLock { sent.append(request) }
        let pieces = self.pieces
        return HTTPReply(status: status, body: AsyncThrowingStream { continuation in
            pieces.forEach { continuation.yield($0) }
            continuation.finish()
        })
    }
}

private func answer(_ stream: AsyncThrowingStream<AIEvent, Error>) async throws -> (text: String, finish: AIFinish?, afterFinish: Int) {
    var text = "", finish: AIFinish?, late = 0
    for try await event in stream {
        switch event {
        case .text(let piece):
            text += piece
            if finish != nil { late += 1 }
        case .finished(let how):
            finish = how
        }
    }
    return (text, finish, late)
}

private func body(_ request: URLRequest) throws -> [String: Any] {
    let data = try #require(request.httpBody)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private let question = AIRequest(
    instructions: "Answer in one sentence.",
    messages: [
        .user("Hello"),
        .assistant("Hello. What can I do for you?"),
        AIMessage(role: .user, parts: [.text("What is in this picture?"), .image(Data([1, 2, 3]), mediaType: "image/png")]),
    ],
    preference: .fast)

private func scratchSettings() -> AISettings {
    AISettings(defaults: UserDefaults(suiteName: "offair-tests-" + UUID().uuidString)!)
}

// MARK: Claude API

private let claudeStream = """
event: message_start
data: {"type":"message_start","message":{"id":"msg_1","type":"message","role":"assistant","model":"claude-opus-5-6","content":[],"usage":{"input_tokens":25,"output_tokens":1}}}

event: content_block_start
data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}

event: content_block_delta
data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"abc"}}

event: content_block_stop
data: {"type":"content_block_stop","index":0}

event: ping
data: {"type":"ping"}

event: content_block_start
data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}

event: content_block_delta
data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Hello, "}}

event: content_block_delta
data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"世界 👋"}}

event: content_block_stop
data: {"type":"content_block_stop","index":1}

event: message_delta
data: {"type":"message_delta","delta":{"stop_reason":"end_turn","stop_sequence":null},"usage":{"output_tokens":12}}

event: message_stop
data: {"type":"message_stop"}


"""

@Test func claudeRequestIsWhatTheServiceExpects() throws {
    let url = try #require(URL(string: "https://api.anthropic.com"))
    let request = try AnthropicProvider.urlRequest(for: question, model: "claude-opus-5-6", key: "key-for-tests", baseURL: url)
    #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "x-api-key") == "key-for-tests")
    #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
    #expect(request.value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
    #expect(request.value(forHTTPHeaderField: "content-type") == "application/json")

    let sent = try body(request)
    #expect(sent["model"] as? String == "claude-opus-5-6")
    #expect(sent["stream"] as? Bool == true)
    #expect(sent["max_tokens"] as? Int == 16000)
    #expect(sent["system"] as? String == "Answer in one sentence.")
    #expect((sent["output_config"] as? [String: Any])?["effort"] as? String == "low")
    #expect(sent["fallbacks"] as? String == "default")
    #expect(sent["temperature"] == nil, "the current API version refuses sampling settings")
    #expect(sent["thinking"] == nil, "thinking is always on and takes no setting")
    let messages = try #require(sent["messages"] as? [[String: Any]])
    #expect(messages.map { $0["role"] as? String } == ["user", "assistant", "user"])
    let last = try #require(messages[2]["content"] as? [[String: Any]])
    #expect(last[0]["type"] as? String == "text")
    #expect(last[0]["text"] as? String == "What is in this picture?")
    let source = try #require(last[1]["source"] as? [String: Any])
    #expect(last[1]["type"] as? String == "image")
    #expect(source["type"] as? String == "base64")
    #expect(source["media_type"] as? String == "image/png")
    #expect(source["data"] as? String == "AQID")

    // The key travels in its header and nowhere else.
    #expect(!String(decoding: try #require(request.httpBody), as: UTF8.self).contains("key-for-tests"))
}

@Test func claudeRequestFollowsTheModel() throws {
    let url = try #require(URL(string: "https://api.anthropic.com"))
    let plain = AIRequest(prompt: "Hello", maxOutputTokens: 500)

    // No model stands in for Claude Haiku 5.5 when it declines.
    let haiku = try AnthropicProvider.urlRequest(for: plain, model: "claude-haiku-5-5", key: "k", baseURL: url)
    #expect(try body(haiku)["fallbacks"] == nil)
    #expect(haiku.value(forHTTPHeaderField: "anthropic-beta") == nil)
    #expect((try body(haiku)["output_config"] as? [String: Any])?["effort"] as? String == "medium")
    #expect(try body(haiku)["max_tokens"] as? Int == 500)
    #expect(try body(haiku)["system"] == nil)

    // Older models refuse a request that sets an effort.
    let older = try AnthropicProvider.urlRequest(for: plain, model: "claude-haiku-4-5", key: "k", baseURL: url)
    #expect(try body(older)["output_config"] == nil)
    #expect(try body(older)["fallbacks"] == nil)

    for model in ["claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-6", "claude-sonnet-5-5"] {
        #expect(AnthropicProvider.supportsFallback(model), "\(model)")
        #expect(AnthropicProvider.supportsEffort(model), "\(model)")
    }
    #expect(!AnthropicProvider.supportsFallback("claude-sonnet-5"))
    #expect(AnthropicProvider.supportsEffort("claude-opus-4-8"))
    #expect(AnthropicProvider.effort(for: .thorough) == "high")
}

@Test(arguments: [1, 7, 64, 1 << 20])
func claudeAnswerArrivesPieceByPiece(pieceSize: Int) async throws {
    let transport = ScriptedTransport(claudeStream, pieceSize: pieceSize)
    let settings = scratchSettings()
    settings.setModel("claude-sonnet-5-6", for: AnthropicProvider.providerID)
    let provider = AnthropicProvider(secrets: InMemorySecretStore([AnthropicProvider.keyAccount: "key-for-tests"]), settings: settings, transport: transport)
    #expect(await provider.status() == .ready)
    #expect(provider.model == "claude-sonnet-5-6")

    let result = try await answer(provider.respond(question))
    #expect(result.text == "Hello, 世界 👋", "thinking is not part of the answer, and no character is torn where a piece ends")
    #expect(result.finish == AIFinish(reason: .complete, model: "claude-opus-5-6", inputTokens: 25, outputTokens: 12))
    #expect(result.afterFinish == 0)
    #expect(transport.requests.count == 1)
    #expect(try body(transport.requests[0])["model"] as? String == "claude-sonnet-5-6")
}

@Test func claudeRefusalIsNotAnAnswer() async throws {
    let declined = """
    data: {"type":"message_start","message":{"model":"claude-opus-5-6","usage":{"input_tokens":9}}}
    data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"To do that, first"}}
    data: {"type":"message_delta","delta":{"stop_reason":"refusal","stop_details":{"type":"refusal","category":"cyber"}},"usage":{"output_tokens":4}}
    data: {"type":"message_stop"}
    """
    let provider = AnthropicProvider(secrets: InMemorySecretStore([AnthropicProvider.keyAccount: "k"]), settings: scratchSettings(),
                                     transport: ScriptedTransport(declined))
    let result = try await answer(provider.respond(question))
    #expect(result.finish?.reason == .refused(category: "cyber"))

    let cutOff = declined.replacingOccurrences(of: "\"refusal\",\"stop_details\":{\"type\":\"refusal\",\"category\":\"cyber\"}", with: "\"max_tokens\"")
    let short = AnthropicProvider(secrets: InMemorySecretStore([AnthropicProvider.keyAccount: "k"]), settings: scratchSettings(),
                                  transport: ScriptedTransport(cutOff))
    #expect(try await answer(short.respond(question)).finish?.reason == .lengthLimit)
}

@Test func claudeFailuresSayWhatWentWrong() async throws {
    func provider(_ transport: ScriptedTransport, key: String? = "k") -> AnthropicProvider {
        AnthropicProvider(secrets: InMemorySecretStore(key.map { [AnthropicProvider.keyAccount: $0] } ?? [:]), settings: scratchSettings(), transport: transport)
    }
    func error(_ type: String, _ message: String) -> String {
        "{\"type\":\"error\",\"error\":{\"type\":\"\(type)\",\"message\":\"\(message)\"},\"request_id\":\"req_1\"}"
    }

    await #expect(throws: AIError.rejectedKey(provider: "anthropic-api")) {
        try await answer(provider(ScriptedTransport(status: 401, error("authentication_error", "invalid x-api-key"))).respond(question))
    }
    await #expect(throws: AIError.rateLimited("slow down")) {
        try await answer(provider(ScriptedTransport(status: 429, error("rate_limit_error", "slow down"))).respond(question))
    }
    await #expect(throws: AIError.overloaded) {
        try await answer(provider(ScriptedTransport(status: 529, error("overloaded_error", "Overloaded"))).respond(question))
    }
    await #expect(throws: AIError.invalidRequest("model: not found")) {
        try await answer(provider(ScriptedTransport(status: 404, error("not_found_error", "model: not found"))).respond(question))
    }
    await #expect(throws: AIError.service(status: 500, message: "")) {
        try await answer(provider(ScriptedTransport(status: 500, "not JSON at all")).respond(question))
    }

    // The service can fail after it has started to answer.
    let failsLate = "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hel\"}}\nevent: error\ndata: "
        + error("overloaded_error", "Overloaded") + "\n"
    await #expect(throws: AIError.overloaded) {
        try await answer(provider(ScriptedTransport(failsLate)).respond(question))
    }

    // A connection that closes before the answer is over is not an answer either.
    let stopsEarly = "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hel\"}}\n"
    await #expect(throws: AIError.interrupted) {
        try await answer(provider(ScriptedTransport(stopsEarly)).respond(question))
    }

    // Without a key nothing is sent.
    let untouched = ScriptedTransport(claudeStream)
    let keyless = provider(untouched, key: nil)
    #expect(await keyless.status() == .missingKey)
    await #expect(throws: AIError.missingKey(provider: "anthropic-api")) {
        try await answer(keyless.respond(question))
    }
    await #expect(throws: AIError.missingKey(provider: "anthropic-api")) {
        try await keyless.verify()
    }
    #expect(untouched.requests.isEmpty)
}

@Test func claudeKeyIsCheckedWithARequestThatCostsNothing() async throws {
    let transport = ScriptedTransport("{\"data\":[]}")
    let provider = AnthropicProvider(secrets: InMemorySecretStore([AnthropicProvider.keyAccount: "key-for-tests"]), settings: scratchSettings(), transport: transport)
    try await provider.verify()
    let request = try #require(transport.requests.first)
    #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/models")
    #expect(request.httpMethod ?? "GET" == "GET")
    #expect(request.httpBody == nil)
    #expect(request.value(forHTTPHeaderField: "x-api-key") == "key-for-tests")

    let refused = AnthropicProvider(secrets: InMemorySecretStore([AnthropicProvider.keyAccount: "wrong"]), settings: scratchSettings(),
                                    transport: ScriptedTransport(status: 401, "{\"type\":\"error\",\"error\":{\"type\":\"authentication_error\",\"message\":\"invalid x-api-key\"}}"))
    await #expect(throws: AIError.rejectedKey(provider: "anthropic-api")) {
        try await refused.verify()
    }
}

// MARK: OpenAI API

private let openAIStream = """
event: response.created
data: {"type":"response.created","sequence_number":0,"response":{"id":"resp_1","status":"in_progress","model":"gpt-6.3-astra"}}

event: response.output_item.added
data: {"type":"response.output_item.added","sequence_number":1,"output_index":0,"item":{"id":"msg_1","type":"message","role":"assistant","content":[]}}

event: response.output_text.delta
data: {"type":"response.output_text.delta","sequence_number":2,"item_id":"msg_1","output_index":0,"content_index":0,"delta":"Hello, ","logprobs":[]}

event: response.output_text.delta
data: {"type":"response.output_text.delta","sequence_number":3,"item_id":"msg_1","output_index":0,"content_index":0,"delta":"世界 👋","logprobs":[]}

event: response.output_text.done
data: {"type":"response.output_text.done","sequence_number":4,"item_id":"msg_1","output_index":0,"content_index":0,"text":"Hello, 世界 👋","logprobs":[]}

event: response.completed
data: {"type":"response.completed","sequence_number":5,"response":{"id":"resp_1","status":"completed","model":"gpt-6.3-astra","usage":{"input_tokens":31,"output_tokens":9,"total_tokens":40}}}


"""

@Test func openAIRequestIsWhatTheServiceExpects() throws {
    let url = try #require(URL(string: "https://api.openai.com"))
    let request = try OpenAIProvider.urlRequest(for: question, model: "gpt-6.3-astra", key: "key-for-tests", baseURL: url)
    #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
    #expect(request.httpMethod == "POST")
    #expect(request.value(forHTTPHeaderField: "authorization") == "Bearer key-for-tests")
    #expect(request.value(forHTTPHeaderField: "content-type") == "application/json")

    let sent = try body(request)
    #expect(sent["model"] as? String == "gpt-6.3-astra")
    #expect(sent["stream"] as? Bool == true)
    #expect(sent["store"] as? Bool == false, "the conversation is not kept by the service")
    #expect(sent["instructions"] as? String == "Answer in one sentence.")
    #expect((sent["reasoning"] as? [String: Any])?["effort"] as? String == "low")
    #expect(sent["max_output_tokens"] == nil)
    let input = try #require(sent["input"] as? [[String: Any]])
    #expect(input.map { $0["role"] as? String } == ["user", "assistant", "user"])
    #expect(input[0]["content"] as? String == "Hello")
    #expect(input[1]["content"] as? String == "Hello. What can I do for you?")
    let last = try #require(input[2]["content"] as? [[String: Any]])
    #expect(last[0]["type"] as? String == "input_text")
    #expect(last[0]["text"] as? String == "What is in this picture?")
    #expect(last[1]["type"] as? String == "input_image")
    #expect(last[1]["image_url"] as? String == "data:image/png;base64,AQID")
    #expect(!String(decoding: try #require(request.httpBody), as: UTF8.self).contains("key-for-tests"))

    let unhurried = try OpenAIProvider.urlRequest(for: AIRequest(prompt: "Hello", maxOutputTokens: 300), model: "gpt-6.3-astra", key: "k", baseURL: url)
    #expect(try body(unhurried)["reasoning"] == nil, "the model's own default stands")
    #expect(try body(unhurried)["max_output_tokens"] as? Int == 300)
    #expect(try body(unhurried)["instructions"] == nil)
}

@Test(arguments: [1, 7, 64, 1 << 20])
func openAIAnswerArrivesPieceByPiece(pieceSize: Int) async throws {
    let transport = ScriptedTransport(openAIStream, pieceSize: pieceSize)
    let provider = OpenAIProvider(secrets: InMemorySecretStore([OpenAIProvider.keyAccount: "key-for-tests"]), settings: scratchSettings(), transport: transport)
    #expect(provider.model == "gpt-6.3-astra")
    let result = try await answer(provider.respond(question))
    #expect(result.text == "Hello, 世界 👋")
    #expect(result.finish == AIFinish(reason: .complete, model: "gpt-6.3-astra", inputTokens: 31, outputTokens: 9))
    #expect(result.afterFinish == 0)
    #expect(transport.requests.count == 1)
}

@Test func openAIEndingsAndFailures() async throws {
    func provider(_ transport: ScriptedTransport, key: String? = "k") -> OpenAIProvider {
        OpenAIProvider(secrets: InMemorySecretStore(key.map { [OpenAIProvider.keyAccount: $0] } ?? [:]), settings: scratchSettings(), transport: transport)
    }

    let declined = """
    data: {"type":"response.refusal.delta","item_id":"msg_1","output_index":0,"content_index":0,"delta":"I can't help with that.","sequence_number":1}
    data: {"type":"response.completed","response":{"status":"completed","model":"gpt-6.3-astra","usage":{"input_tokens":5,"output_tokens":7}}}
    """
    let refusal = try await answer(provider(ScriptedTransport(declined)).respond(question))
    #expect(refusal.finish?.reason == .refused(category: nil))
    #expect(refusal.text.isEmpty, "the words of a refusal are not handed on as an answer")

    let cutOff = """
    data: {"type":"response.output_text.delta","delta":"Once upon"}
    data: {"type":"response.incomplete","response":{"status":"incomplete","incomplete_details":{"reason":"max_output_tokens"},"model":"gpt-6.3-astra"}}
    """
    #expect(try await answer(provider(ScriptedTransport(cutOff)).respond(question)).finish?.reason == .lengthLimit)

    let failed = """
    data: {"type":"response.failed","response":{"status":"failed","error":{"code":"server_error","message":"The model failed to generate a response."}}}
    """
    await #expect(throws: AIError.service(status: 200, message: "The model failed to generate a response.")) {
        try await answer(provider(ScriptedTransport(failed)).respond(question))
    }
    await #expect(throws: AIError.rateLimited("Rate limit reached.")) {
        try await answer(provider(ScriptedTransport("data: {\"type\":\"error\",\"code\":\"rate_limit_exceeded\",\"message\":\"Rate limit reached.\",\"param\":null}\n")).respond(question))
    }
    await #expect(throws: AIError.rejectedKey(provider: "openai-api")) {
        try await answer(provider(ScriptedTransport(status: 401, "{\"error\":{\"message\":\"Incorrect API key provided.\",\"type\":\"invalid_request_error\",\"code\":\"invalid_api_key\"}}")).respond(question))
    }
    await #expect(throws: AIError.interrupted) {
        try await answer(provider(ScriptedTransport("data: {\"type\":\"response.output_text.delta\",\"delta\":\"Once\"}\n\ndata: [DONE]\n")).respond(question))
    }

    let untouched = ScriptedTransport(openAIStream)
    await #expect(throws: AIError.missingKey(provider: "openai-api")) {
        try await answer(provider(untouched, key: nil).respond(question))
    }
    #expect(untouched.requests.isEmpty)

    let check = ScriptedTransport("{\"object\":\"list\",\"data\":[]}")
    try await provider(check, key: "key-for-tests").verify()
    #expect(check.requests.first?.url?.absoluteString == "https://api.openai.com/v1/models")
    #expect(check.requests.first?.value(forHTTPHeaderField: "authorization") == "Bearer key-for-tests")
}

// MARK: What the two share

@Test func linesAreTheSameWhereverTheBytesAreCut() {
    let text = "first\r\nsecond\n\nfourth 世界\nrest without an ending"
    let bytes = Array(text.utf8)
    for cut in 0...bytes.count {
        var splitter = LineSplitter()
        var lines = splitter.append(Data(bytes[..<cut]))
        lines += splitter.append(Data(bytes[cut...]))
        #expect(lines == ["first", "second", "", "fourth 世界"], "cut at \(cut)")
        #expect(splitter.finish() == "rest without an ending")
        #expect(splitter.finish() == nil)
    }
}

@Test func settingsKeepTheChoiceAndNothingSecret() {
    let name = "offair-tests-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AISettings(defaults: defaults)
    #expect(settings.providerID == nil)
    #expect(settings.model(for: "anthropic-api") == nil)
    settings.providerID = "openai-api"
    settings.setModel("  claude-haiku-5-5 \n", for: "anthropic-api")
    #expect(AISettings(defaults: defaults).providerID == "openai-api")
    #expect(AISettings(defaults: defaults).model(for: "anthropic-api") == "claude-haiku-5-5")
    settings.setModel("   ", for: "anthropic-api")
    #expect(settings.model(for: "anthropic-api") == nil, "an empty name means the default again")

    let secrets = InMemorySecretStore()
    #expect(try! secrets.secret(for: "a") == nil)
    try! secrets.setSecret("one", for: "a")
    #expect(try! secrets.secret(for: "a") == "one")
    try! secrets.setSecret("", for: "a")
    #expect(try! secrets.secret(for: "a") == nil)
}

@MainActor
@Test func serviceAsksTheProviderTheUserChose() async throws {
    let service = AIService(settings: scratchSettings())
    await #expect(throws: AIError.noProvider) {
        try await answer(service.respond(question))
    }

    let secrets = InMemorySecretStore([AnthropicProvider.keyAccount: "k", OpenAIProvider.keyAccount: "k"])
    service.add(AnthropicProvider(secrets: secrets, settings: service.settings, transport: ScriptedTransport(claudeStream)))
    service.add(OpenAIProvider(secrets: secrets, settings: service.settings, transport: ScriptedTransport(openAIStream)))
    #expect(service.providers.map(\.id) == ["anthropic-api", "openai-api"])
    #expect(service.current?.id == "anthropic-api", "the first, until the user chooses")
    #expect(try await answer(service.respond(question)).finish?.model == "claude-opus-5-6")

    service.select("openai-api")
    #expect(service.current?.id == "openai-api")
    #expect(try await answer(service.respond(question)).finish?.model == "gpt-6.3-astra")
    service.select("no-such-provider")
    #expect(service.current?.id == "openai-api")

    // Adding a provider again replaces it and keeps its place.
    service.add(AnthropicProvider(secrets: InMemorySecretStore(), settings: service.settings, transport: ScriptedTransport(claudeStream)))
    #expect(service.providers.map(\.id) == ["anthropic-api", "openai-api"])
    #expect(await service.provider(id: "anthropic-api")?.status() == .missingKey)
}

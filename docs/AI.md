# Models

A tool can ask a model. The app comes with two tools that do, the AI chat and the Question Helper, and with two services to ask: the Claude API and the OpenAI API. Each service needs a key of your own. OffAir has no server and no account of its own.

Both services are reached the way their documentation describes. So far no request from OffAir has gone to either of them: the tests answer from a script. [TESTED.md](TESTED.md) says what was checked.

## What leaves your Mac

- What you type into the chat, the earlier turns of the same conversation and one fixed instruction ("be brief, answer in plain text") go to the service you chose, over HTTPS, straight from this Mac.
- In the Question Helper, the picture of the question, an optional note and one fixed instruction go to the service you chose. The answer comes back piece by piece. The picture and the answer stay in memory; nothing is written to disk.
- A key goes only to the service it belongs to, as a header of the request.
- Nothing is sent before you send a question. The one exception is the Check button in the settings, which asks the service for its list of models to see whether it accepts the key.
- The chat keeps the conversation in memory. It is gone when you choose New Conversation, close the window or quit. Nothing is written to disk.
- What the service keeps is the service's matter. OffAir asks OpenAI not to store the answer (`store: false`). The Claude API has no such switch in a request: your account's terms decide.

Hiding the window keeps the conversation out of your screen share. It does not keep it from the service. The Question Helper window cannot be hidden: it captures a picture and lets a model answer, so everyone watching your screen sees it.

## Keys

Choose **⋯ › AI Settings…**, or press ⌘, while the keyboard is in the island or in an OffAir window. Paste the key and press Return. The field empties, and from then on the app shows only whether a key is stored, never the key. The settings window is hidden from screen sharing like the others, so a key that you paste while you share your screen is not in the picture.

The keys are generic passwords in your login keychain, filed under the app's bundle identifier (`io.github.remyuu.offair`, or your own if you built the app under another name). They are not in the app's defaults, in a file of the app, in a log or on a command line. **Remove Key** deletes the entry. Keychain Access shows and deletes it too.

macOS ties a keychain entry to the program that wrote it. `scripts/make-app.sh` signs the app ad hoc, so every rebuild is a new program to the keychain, and the system then asks whether the app may read the entry. If you rebuild often, expect that question.

## The services

| | Claude API | OpenAI API |
|---|---|---|
| Request | `POST https://api.anthropic.com/v1/messages` | `POST https://api.openai.com/v1/responses` |
| Model by default | `claude-opus-5-6` | `gpt-6.3-astra` |
| Key check | `GET /v1/models` | `GET /v1/models` |

The model field of the settings takes any model name of the service. The default is not written down, so a later version of OffAir can move it.

Answers are streamed. A redirect is refused and not followed, so a key never travels to another host than the one above.

**Claude API.** Requests carry the API version `2026-10-21`. How long the model thinks is left to the model. A request's `preference` sets the effort (`low`, `medium`, `high`) for the models that take one. For the models that support it, the request also carries `fallbacks: "default"`: when the model declines a request, the service may hand it to another one, and `AIFinish.model` says which model answered. A conversation goes back to the service as text, without the model's thinking from earlier turns. Claude Opus 5.6 is not served to organizations that have zero data retention; choose `claude-opus-5-5` there.

**OpenAI API.** Requests carry `store: false`. `preference: .fast` asks for low reasoning effort; otherwise the service's default applies.

**When a service declines.** Both services can decline to answer. The adapters report that as `.refused`, and the tool removes what had arrived before, because a refused answer is not an answer.

## A question in a picture

The Question Helper sends a message with an image part and a text part. Both services accept pictures. Its **Answer** mode uses `preference: .fast` and asks for the final answer first; **Explain** uses `.balanced` and asks for the steps. A picture larger than 2048 pixels on its long side or 4.5 MB is reduced and encoded before it is sent. The tool declares `.camera` and `.aiAnswer`, so its surface is `.shared`: it gets an ordinary window that cannot be hidden and is not offered in the island.

## In a tool

A tool that wants a model says so in its manifest, with `.aiAnswer` or `.aiTranslate`. Then `context.ai` is its way to the model:

```swift
@MainActor
final class RewordTool: OffAirTool {
    static let manifest = ToolManifest(
        id: "reword",
        name: ["en": "Reword", "zh-Hans": "改写", "ja": "言い換え"],
        symbol: "text.quote",
        needs: [.aiAnswer, .network])

    let output = OffAirTextView.makeScrollable()
    private let context: ToolContext
    private var answering: Task<Void, Never>?

    init(context: ToolContext) {
        self.context = context
    }

    func makeView() -> NSView { output.scrollView }

    func reword(_ text: String) {
        answering?.cancel()
        output.textView.string = ""
        let stream = context.ai.respond(AIRequest(instructions: "Say this more simply.", prompt: text, preference: .fast))
        answering = Task { [weak self] in
            do {
                for try await event in stream {
                    switch event {
                    case .text(let piece):
                        self?.output.textView.string += piece
                    case .finished(let finish):
                        // What a service wrote before it declined is not an answer.
                        if case .refused = finish.reason { self?.output.textView.string = "" }
                    }
                }
            } catch {
                self?.output.textView.string = "\(error)"
            }
        }
    }
}
```

- An `AIRequest` holds instructions, the conversation and a preference: `.fast`, `.balanced` or `.thorough`. It names no service and no model. The user chooses those.
- A message can carry pictures: `AIMessage(role: .user, parts: [.text("What is this?"), .image(png, mediaType: "image/png")])`.
- The answer arrives as `.text` pieces and ends with `.finished`, which says whether the answer is complete, was cut off at the length limit or was refused. Anything else ends the stream with an `AIError`.
- Cancelling the task that reads the stream cancels the request.
- `context.ai.destination` is the name of the service and of the model, to show the user where their text goes before they send it. `context.ai.status()` says whether a request could be sent, without going to the network. `context.ai.showSettings()` opens the settings.
- A tool never sees a key.
- For a tool that declared neither capability, every request fails with `AIError.notDeclared`.

The rule about hidden places applies: a tool that captures the screen, the system's sound or the camera and declares `.aiAnswer` has to be `surface: .shared`. See [TOOLS.md](TOOLS.md).

## Another service

A service is a type that conforms to `AIProvider`. This one needs no network and no key, which makes it handy for trying a tool:

```swift
/// Answers with the question itself, a word at a time. For trying a tool without a key.
struct EchoProvider: AIProvider {
    let id = "echo"
    let name = "Echo"
    let supports: Set<AIFeature> = [.text, .streaming]
    let model = "echo-1"

    func status() async -> ProviderStatus { .ready }
    func verify() async throws {}

    func respond(_ request: AIRequest) -> AsyncThrowingStream<AIEvent, Error> {
        let words = (request.messages.last?.text ?? "").split(separator: " ")
        return AsyncThrowingStream { continuation in
            for (index, word) in words.enumerated() {
                continuation.yield(.text((index == 0 ? "" : " ") + word))
            }
            continuation.yield(.finished(AIFinish(reason: .complete, model: "echo-1")))
            continuation.finish()
        }
    }
}
```

Add it before the app starts:

```swift
AIService.shared.add(EchoProvider())
```

The settings list every provider under "Tools ask". The key and model fields exist only for the two services the app comes with. A provider of your own that needs a secret gets a `SecretStore` handed in, as `AnthropicProvider` does; `KeychainStore` is the one that keeps secrets in the keychain.

An adapter for another service that speaks HTTP and streams server-sent events belongs in `Sources/OffAirKit/AI`, beside the two that are there. `AnswerStream` does the transport and the errors. The adapter writes the request and an `AnswerParser` that turns the service's events into `AIEvent`s. `AnthropicProvider.swift` and `OpenAIProvider.swift` are each under two hundred lines that way.

## What is not there yet

- Programs on this Mac that answer for a subscription, such as the Codex command line. The interface has room for them (`ProviderStatus.notInstalled`, `.notSignedIn`).
- Markdown in the chat. The model is asked for plain text.
- Saving a conversation.
- A choice of service or model per tool. There is one choice for all tools.
- A search of the web or of a question bank. The Question Helper reads the picture with the model chosen in the settings; it does not call a search API.

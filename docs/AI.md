# Models

OffAir currently uses the OpenAI API exclusively. AI Workbench, Live Translation and Interview Assistant share a default GPT model and one API key. You can change the model in **AI Settings** (⌘,).

## Picking a model

The first four choices cover different tasks. Try **GPT-6.3 Astra** (the default) for complex reasoning, **GPT-6.2 Sol** for everyday tasks, **GPT-6.1 Terra** for images and writing, or **GPT-6 Luna** for low-cost batches. See the [OpenAI model guide](https://developers.openai.com/api/docs/models) for capabilities and pricing.

The menu also includes GPT-6.2 Astra, GPT-6.1 Sol, GPT-6 Astra, GPT-6 Sol, GPT-5.6 Sol, Terra and Luna, GPT-5.5, GPT-5.4, GPT-5.4 mini and GPT-5.2. All 15 options accept images and stream text. The menu and outgoing requests use the same list in [OpenAIProvider.swift](../Sources/OffAirKit/AI/OpenAIProvider.swift).

**Check key and models** requests [the account’s model list](https://developers.openai.com/api/reference/resources/models/methods/list) from OpenAI. For this settings session, models absent from that list appear dimmed. Choose another model if the current one is missing. The check leaves your selection alone and sends no prompt. Model access, quota and billing depend on your account.

On upgrade, an older service selection resolves to OpenAI. OffAir keeps a supported OpenAI model selection and uses the default for unrecognized names. Keys for other services stay untouched in Keychain.

## What leaves your Mac

- In AI Workbench, each request includes the selected task, one text item or one or more images, and optional instructions. A PDF page is rendered locally and sent as an image. Solve Screen submits one whole display under the pointer immediately, even with automatic imports turned off. Select Area waits for Start unless automatic imports are enabled. Files are identified by name only in the local queue. When you explicitly select automatic processing, a successful import starts a run. Each request can incur API charges.
- The speech tools use on-device recognition. After a pause or final transcription, text is sent for translation or to generate a suggested interview answer. The interview background field, when filled, accompanies each question. Audio buffers are not sent to the model.
- OffAir sends your key to OpenAI in the Authorization header.
- Model requests start when you submit content, when you enable automatic processing and import, or when you start a speech tool and it transcribes a phrase.
- OffAir sets `store: false` on each request. Your OpenAI account terms govern data retention.

Every tool starts with screen sharing protection enabled. Screen sharing settings do not limit what model providers receive. Local task templates and settings persist. The app keeps daily model usage totals without prompt text, answers, images, audio or keys. Clipboard copies and CSV exports are outside the app.

## Usage

The **This Mac** dashboard reads the local usage database in read-only mode. It covers session and proxy activity already synced on this Mac. The reader combines detail records and archived local days, accounts for cache-inclusive input and excludes matching successful proxy duplicates. Cost estimates come from the same local records. These records stay on the device and remain separate from the OffAir ledger. A missing database is reported explicitly.

The separate OffAir API view counts model calls from this installation. Cancelled or unsuccessful streams may count as requests without token data. The price editor applies your USD rates per million tokens to all days for each model. If usage or pricing is incomplete the estimate is unavailable. It excludes subscriptions and non-token fees.

OpenAI input totals include the cached portion. The ledger subtracts reported reads and writes before pricing ordinary input. [OpenAI prompt caching](https://developers.openai.com/api/docs/guides/prompt-caching)

The hit rate divides cache reads by total input, including reads and writes. The chart can switch between tokens, requests and estimated cost.

## Keys

Open **⋯ › AI Settings…**, paste your OpenAI API key and press Return or click **Save**. Saving checks the format locally and clears the field. Only **Check key and models** contacts OpenAI from this window.

The app stores the key as a generic password under its bundle identifier (`io.github.remyuu.offair` by default) and account `openai-api-key`. **Remove Key** deletes this entry. You can also manage it in Keychain Access.

macOS ties a keychain entry to the program that wrote it. `scripts/make-app.sh` signs the app ad hoc, so every rebuild is a new program to the keychain, and the system then asks whether the app may read the entry. If you rebuild often, expect that question.

## OpenAI requests

OffAir streams answers from `POST https://api.openai.com/v1/responses` and checks keys with `GET https://api.openai.com/v1/models`. The transport rejects redirects. Fast requests set reasoning effort to `low`. Other requests use the model’s default. When the model declines, the adapter reports `.refused` and the tool removes any partial answer.

The tests use a scripted transport. See [TESTED.md](TESTED.md) for coverage and limitations.

## AI Workbench

Quick answers use fast mode. Explanations use balanced mode. Other tasks include translation, summarization, text extraction, editing and local templates. Select the task before importing. A workbench model selection applies to future submissions in that workbench only. Each job remembers its model until stopped or removed. Question modes split numbered questions with their answer choices, blocks separated by blank lines, or simple line-by-line lists. Other actions keep a pasted document together. The queue sends requests in order, without carrying over previous answers.

The long side of a normalized image is limited to 2048 pixels and the encoded image to 4.5 MB. Drag in pictures, select files, use the camera or draw a screen rectangle. The app never starts a continuous screen recording for this tool. You can group two to four waiting images as one request.

Account errors and rate limits pause the run. A bad input only fails that row. Stop leaves partial text marked as stopped. Resume resubmits the stopped row and any remaining queued items. Once the queue is empty, Retry targets failed or truncated rows. Declined responses are discarded. You can repeat a single item from the window. The CSV contains the input text or filename, task, state, output and details.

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

- An `AIRequest` holds instructions, the conversation and a preference: `.fast`, `.balanced` or `.thorough`. The app supplies the model chosen in AI Settings.
- A message can carry pictures: `AIMessage(role: .user, parts: [.text("What is this?"), .image(png, mediaType: "image/png")])`.
- The answer arrives as `.text` pieces and ends with `.finished`, which says whether the answer is complete, was cut off at the length limit or was refused. Anything else ends the stream with an `AIError`.
- Cancelling the task that reads the stream cancels the request.
- `context.ai.destination` is the name of the service and of the model, to show the user where their text goes before they send it. `context.ai.status()` says whether a request could be sent, without going to the network. `context.ai.showSettings()` opens the settings.
- A tool never sees a key.
- For a tool that declared neither capability, every request fails with `AIError.notDeclared`.

The host provides the same window protection for capture and text-only tasks. See [TOOLS.md](TOOLS.md).

## Custom OffAirKit hosts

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

In your own host, register the provider before starting any tools.

```swift
AIService.shared.add(EchoProvider())
```

The bundled app registers only `OpenAIProvider`. Other adapters are available to library hosts that register them explicitly and provide their own settings. Pass a `SecretStore` to adapters that need credentials. `KeychainStore` uses the login keychain.

## What is not there yet

- Programs on this Mac that answer for a subscription, such as the Codex command line. The interface has room for them (`ProviderStatus.notInstalled`, `.notSignedIn`).
- A search of the web or of a question bank. AI Workbench sends input to the selected model without querying a search API.

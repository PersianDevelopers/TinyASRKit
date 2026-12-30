# TinyASRKit

[![Checks](https://github.com/PersianDevelopers/TinyASRKit/actions/workflows/checks.yml/badge.svg)](https://github.com/PersianDevelopers/TinyASRKit/actions/workflows/checks.yml)
[![Licence](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)
![Platforms](https://img.shields.io/badge/platforms-iOS%2017%20%7C%20macOS%2014-lightgrey)

Speech to text in more than 70 languages, on the device, from Swift. TinyASRKit runs the small
[tinyasr](https://github.com/dkaraush/tinyasr) models on iPhone, iPad and Mac: live speech and recorded files, with the
time of every word. Nothing is sent anywhere.

This is an independent package, not an official tinyasr project.

## Requirements

| To | You need |
|---|---|
| Run it | iOS 17 or macOS 14, on Apple silicon. Not Intel Macs, Mac Catalyst or other Apple systems. |
| Build an app with it | Xcode 27; it is tested with 27.2. **Not Rust**: the compiled engine is in the package. |
| Recognise speech | a model for your language, about 40 MB, and the voice detector, 2 MB. See [Models](#models). |
| Change the engine | Rust 1.101.0, which `scripts/build-engine.sh` installs inside this folder if it is missing. |

It adds about 1 MB to an app, without the models.

## Install

In Xcode, choose File > Add Package Dependencies and paste:

```
https://github.com/PersianDevelopers/TinyASRKit
```

Choose **Up to Next Minor Version** from `0.1.0`: until 1.0, a new minor version may change the API. In a
`Package.swift`:

```
.package(url: "https://github.com/PersianDevelopers/TinyASRKit", .upToNextMinor(from: "0.1.0"))
```

## Models

The package contains no models. They are in
[tinyasr's repository](https://github.com/dkaraush/tinyasr/tree/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models): one
`.tzf` file for each group of languages, about 35 MB packed, and `silero_vad.onnx`, which finds speech and is always
needed. Unpack the `.gz` files, and use the ones from this commit: a newer model may need a newer engine.

## A recording

Any audio file that `AVAudioFile` can open. Words arrive a sentence at a time.

```swift
func transcribe(_ recording: URL, recognizer: URL, voiceDetector: URL) async throws -> String {
    let model = try await SpeechModel.load(recognizer: recognizer, voiceDetector: voiceDetector)
    var words: [Word] = []
    for try await progress in model.transcribe(recording, language: "en") {
        words += progress.words
        print("\(Int(progress.fraction * 100))%")
    }
    return words.text
}
```

## Live speech

`audio` is 16 kHz, one channel. `SampleConverter` makes that from the buffers of a microphone.

```swift
func caption(_ audio: AsyncStream<[Float]>, with model: SpeechModel) async throws {
    let session = try model.liveSession(language: "en")
    var final: [Word] = []

    func show(_ events: [LiveEvent]) {
        for event in events {
            switch event {
            case .final(let words): final += words
            case .provisional(let words): print(final.text, words.text)
            case .pause: break
            }
        }
    }

    for await samples in audio {
        show(try await session.push(samples))
    }
    show(try await session.finish())
    print(final.text)
}
```

## Good to know

- **One language at a time.** You choose it; the engine does not detect it. `model.languages` lists the codes.
- **Accuracy differs a lot between languages.** tinyasr publishes scores for clean, read speech. Real recordings are
  harder, so test with your own.
- **Heat.** Live speech saves power unless you ask it not to. In our tests an iPhone 15 stayed cool for 30 minutes with
  it, and overheated after 26 without. Already warm and charging, it overheated within 5 even with it.
- **Slow devices.** If the engine cannot keep up, audio waits in memory. Compare what you have pushed with the clock, and
  stop when it falls behind.
- **Errors in the engine** do not end your app. `push` and `finish` throw `TinyASRError.engineFailed`, and you can start
  again with the same model. Two things cannot be caught: a mistake in the engine's low-level code, and running out of
  memory. So save long recordings as you go.
- **Recordings** use the engine's simple search, with a second look at long stretches without words. In our test of 36
  languages this got about 14% of the words wrong, and the engine's own setting about 20%, because it leaves
  sentences out. We tuned it on the same recordings, so expect a smaller gain on yours.
- **Cancelling.** If the task is cancelled, the loop throws `CancellationError`: what you have is not complete.
- **New versions** may add cases to `LiveEvent` and `TinyASRError`.

## Credits

- [tinyasr](https://github.com/dkaraush/tinyasr) by Dmytro Karaush: the engine and the models. Apache 2.0.
  The engine here has [small changes](Engine/tinyasr.patch).
- [Silero VAD](https://github.com/snakers4/silero-vad): finds the speech. MIT.
- [YODAS v3](https://huggingface.co/datasets/espnet/yodas3) by ESPnet: most of the training data. CC BY 3.0.
- [kotib.ai](https://kotib.ai/): helped tinyasr with the Uzbek model.

[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) has the details.

TinyASRKit itself is under the [MIT License](LICENSE). The engine and the models are tinyasr's, under the
[Apache License 2.0](Binaries/tinyasr-LICENSE.txt); an app that ships them must include that text too.

# Third-party notices

An app that uses TinyASRKit ships the first three. It must show their notices, and those of the models it uses.

## tinyasr

<https://github.com/dkaraush/tinyasr>, by Dmytro Karaush, commit `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`. Code and
models are under the Apache License 2.0; the text is in
[tinyasr-LICENSE.txt](Binaries/tinyasr-LICENSE.txt). The code is changed in four files, so
that an error in the engine does not end the app: see [Engine/tinyasr.patch](Engine/tinyasr.patch). The added file
`Engine/guarded.rs` is part of TinyASRKit.

## Rust standard library 1.101.0

Copyright The Rust Project Developers (see <https://thanks.rust-lang.org>). Under the Apache License 2.0 or the MIT
licence, with parts under others. The full notices are beside the library, in
[Rust-standard-library-licences.html](Binaries/Rust-standard-library-licences.html). Whoever ships the library must ship them too.

## Silero VAD

<https://github.com/snakers4/silero-vad>. The model `silero_vad.onnx`.

```
MIT License

Copyright (c) 2020-present Silero Team

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Training data of the models

- YODAS v3 by ESPnet, <https://huggingface.co/datasets/espnet/yodas3>,
  [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/). Its page credits each source.
- The Uzbek model was made together with [kotib.ai](https://kotib.ai/).

## Test clips

`Tests/TinyASRKitTests/Clips/` has recordings from [FLEURS](https://huggingface.co/datasets/google/fleurs) by Google,
under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). `en.wav` and `ka.wav` are unchanged; `is.wav` is two
recordings joined, with half a second of silence after each, as 16-bit audio. They are not part of the library.

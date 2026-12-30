# Contributing

Thank you for helping. Please open an issue before a large change, so that we agree on it first.

```sh
scripts/fetch-test-data.sh  # downloads the test models, about 145 MB
scripts/check.sh            # every check that runs on a pull request
```

- You need Xcode 27.2 on an Apple silicon Mac, and nothing else.
- The compiled engine is in `Binaries/`. Only a change in `Engine/`, or of the tinyasr commit, needs
  `scripts/build-engine.sh`, which installs Rust inside `.engine/` if you do not have the right version. Commit what it
  makes.
- Write the test first, and see it fail.
- Every change needs `scripts/check.sh` to end with `All checks passed`.
- `swift format --in-place --recursive Package.swift Sources Tests` fixes the layout.
- After a change to how the engine is called, also run every model:
  `TINYASR_MODELS=/path/to/models swift test -c release -Xswiftc -enable-testing --filter EveryModel`
- Wrong words are usually the model's doing. Please report those to
  [tinyasr](https://github.com/dkaraush/tinyasr/issues), and anything about this package here.

By contributing you agree that your work is under the [MIT License](LICENSE).

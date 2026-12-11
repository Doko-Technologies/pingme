# Contributing to PingMe

## Set up and build

Use macOS with Apple Command Line Tools or Xcode. Use Swift 5.9 or newer to build and Swift 6 or newer to run the test suite. From the repository root:

```bash
xcode-select -p
xcrun swift --version
./mac/build.sh
./mac/install.sh
open /Applications/PingMe.app
```

The build and installation are separate. Quit PingMe before replacing the installed bundle. Use synthetic messages and an isolated test profile when exercising the UI.

## Run tests

With full Xcode selected, run the same Swift Testing command used by [macOS CI](.github/workflows/macos.yml):

```bash
xcrun swift test --build-system native --disable-xctest
```

Standalone CLT with Swift 6.4 may need explicit framework lookup. Check that the framework exists first.

```bash
frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
test -d "$frameworks/Testing.framework"
xcrun swift test --build-system native --disable-xctest \
  -Xswiftc -F"$frameworks" -Xlinker -rpath -Xlinker "$frameworks"
```

Some standalone CLT setups fail to initialize the default SwiftPM build system. The native fallback is deprecated in Swift 6.4. If the selected CLT lacks `Testing.framework`, select a full Xcode toolchain for tests. The app build and standalone evaluator do not require Swift Testing. [SwiftPM 6.4 notes](https://docs.swift.org/latest/documentation/packagemanagerdocs/6.4/) · [SwiftPM initialization issue](https://github.com/swiftlang/swift-package-manager/issues/10561)

The tests use synthetic messages, fake credential storage, and mocked provider responses. They require no live account or model.

## Local Ollama evaluation

Run `./scripts/evaluate.sh qwen2.5:3b` with a trusted loopback Ollama instance, cloud features disabled, and an already installed model. The evaluator uses `swiftc`, sends only repository fixtures, and downloads nothing. Set `PINGME_EVAL_OLLAMA_ADDRESS` for a non-default loopback endpoint. The default is `http://127.0.0.1:11434`.

Choose `PINGME_EVAL_DATASET=expanded` or `holdout` to complement the original 10-case baseline. Keep holdout results separate. Use `PINGME_EVAL_STRATEGY=batch` or `independent`. Independent mode evaluates one enabled rule per request, sequentially, without changing production behavior. Set `PINGME_EVAL_TRACE=1` to inspect JSON-escaped raw responses from synthetic inputs. Reports include rule-level precision, recall, F1, failure counts, failed cases, request counts, and latency. A model run is optional and outside offline CI.

The expanded suite has 50 cases, and the holdout has 15. Invalid responses and provider failures count missed expected matches as false negatives. Partially valid responses receive credit for verified matches and known negatives. The request count includes schema fallback attempts and excludes model preflights. Per-email latency includes all attempts, and batch per-rule latency is amortized over enabled rule and email pairs.

## Make a change

1. Fork the repository if needed and create a focused branch, such as `git switch -c fix/notification-status`.
2. Follow the existing Swift conventions. Keep provider-specific behavior in adapters and use mock transports for network tests. Add focused tests for changed behavior.
3. Open a pull request describing the problem, the change, verification, and any effect on permissions, storage, or data transmitted to providers. Include sanitized screenshots for UI changes when useful.

Use the issue templates for bugs and feature proposals. For bugs, include the macOS version, CPU architecture, toolchain, reproduction steps, and expected versus actual behavior. For proposals, explain the user problem and scope. Report vulnerabilities through the process in [SECURITY.md](SECURITY.md).

Never post credentials, OAuth JSON, tokens, private rules or email content, Keychain exports, or sensitive screenshots. Use synthetic fixtures and check staged files before every commit.

## Extend providers

[PingMeCore](Sources/PingMeCore/Providers.swift) defines `EmailProvider`, `AIProvider`, and `NotificationProvider`. The macOS app supplies adapters under [mac/Providers](mac/Providers) and chooses them in the [watcher](mac/Watcher.swift). Email adapters fetch messages and excerpts. AI adapters use the shared classification contract and validator. Notification adapters submit to an application-selected channel and report errors to the retry loop. Keep destinations and credentials outside classifier inputs. For new integrations, describe explicit consent, data flow, and how offline tests cover failures. [Architecture](docs/ARCHITECTURE.md)

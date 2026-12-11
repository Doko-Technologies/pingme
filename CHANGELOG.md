# Changelog

## v0.1.0 — Initial source release (draft)

- Native SwiftUI app and menu bar controls for background Gmail monitoring.
- Read-only Google OAuth and macOS Keychain storage for provider credentials.
- Natural-language rules with per-rule channels and a synthetic rule tester.
- Local Ollama and explicitly enabled OpenAI classification, with evidence and deadline validation.
- Mac notifications and optional Twilio SMS, Activity history, privacy controls, and a synthetic notification diagnostic.
- Standalone Apple Command Line Tools build, separate installer, and optional local Ollama evaluator.

Classification varies by model and can miss relevant email. A provider timeout after acceptance may cause a duplicate alert. macOS 14 is the deployment target. Runtime on macOS 14 and Intel compatibility are unverified. Optional paid workflows were not fully live-tested. Local builds are ad hoc signed and no notarized or prebuilt binary is planned.

See the [draft GitHub release notes](docs/RELEASE-v0.1.0.md) for verification and installation.

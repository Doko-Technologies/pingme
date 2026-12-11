# PingMe v0.1.0 — Draft GitHub release notes

**Your inbox. Your AI. Your rules.**

PingMe is a native macOS app for deciding which Gmail messages deserve an alert. Bring your own credentials, define rules in natural language, and run classification locally with Ollama or optionally with OpenAI. Use Mac alerts and optional Twilio SMS. PingMe has no telemetry, central backend, or subscription. Optional services may charge for usage.

## Highlights

- Read-only Gmail monitoring with Keychain credential storage.
- Rule editing and synthetic testing, verified evidence, and optional deadline retention.
- Menu bar controls, Activity history, privacy settings, and a test notification that works independently of Gmail and AI.
- Native Swift source build and a separate installer.

## Build and install

With Apple's Command Line Tools and Swift installed, run from the repository root:

```bash
./mac/build.sh
./mac/install.sh
open /Applications/PingMe.app
```

This is a source-only release. Builds are ad hoc signed for local use. No Developer ID signing, notarization, or prebuilt binary is planned. [Setup and troubleshooting](../README.md)

## Verification and limits

The offline suite has 50 regression tests. Live Gmail classification and Mac notification presentation were manually verified on the development Mac. macOS 14 is the deployment target and remains unverified at runtime. Intel compatibility and full live coverage of optional paid workflows remain unverified.

Classification accuracy varies by model and rules. Relevant messages can be missed. If a provider accepts an alert and times out before confirming it, a subsequent retry can deliver a duplicate.

An open-source project by Doko Technologies. [MIT license](../LICENSE)

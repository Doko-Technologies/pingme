<p align="center">
  <img src="branding/pingme-logo.svg" alt="The Ping, the official PingMe logo" width="112">
</p>

# PingMe

**Your inbox. Your AI. Your rules.**

PingMe is a local-first, open-source macOS app that monitors Gmail and alerts you when an email matches your natural-language rules. It helps you notice the messages that need your attention without checking the inbox constantly or relying on fixed keyword filters.

Bring your own credentials and choose local AI through Ollama or optional cloud AI through OpenAI. PingMe has no centralized backend, telemetry, or subscription. Optional third-party services such as OpenAI and Twilio may charge for usage.

<p align="center">
  <img src="assets/screenshots/overview.png"
       alt="PingMe Dashboard" width="850">
</p>

[Install](#quick-start) · [Set up providers](#connect-gmail) · [Privacy](PRIVACY.md) · [Troubleshooting](#troubleshooting) · [Contribute](CONTRIBUTING.md)

## What PingMe does

- Monitors Gmail in the background with controls in the macOS menu bar.
- Classifies incoming messages against named rules you can edit, pause, and test with synthetic examples.
- Sends native Mac notifications and optional Twilio SMS with per-rule channel choices.
- Shows recent matches and delivery status in Activity, with optional retention of verified excerpts and deadlines.

## How it works

PingMe reads incoming inbox messages through Google's Gmail API and sends an excerpt and your active rule conditions to your chosen classifier. It checks returned rule IDs, evidence, and deadlines against the supplied text before using the result. Your rules and notification settings determine which channels receive an alert. Activity shows matching rules and submission status. [Architecture](docs/ARCHITECTURE.md)

## Quick start

**Requirements.** The deployment target is macOS 14. Apple Silicon source builds have been verified with standalone Apple Command Line Tools and Swift 6.4. Building requires Swift 5.9 or newer. A Gmail account and your own Google desktop OAuth client are needed for live monitoring. Use a compatible local Ollama install and model, or opt into OpenAI.

Install Apple's Command Line Tools with `xcode-select --install` if needed, then check `xcode-select -p` and `xcrun swift --version`. Full Xcode is optional for building. From the repository root:

```bash
./mac/build.sh
./mac/install.sh
open /Applications/PingMe.app
```

The build is ad hoc signed and intended for local use. This release is source-only. The installer refuses to replace a running copy and asks before updating an existing installation. It runs without sudo and only replaces the application bundle. If you lack permission to write to Applications, use Finder or ask an administrator.

Launch from **Applications**. This restored notification banners on the development Mac. The underlying macOS registration issue remains unconfirmed.

## Connect Gmail

1. Create or select a Google Cloud project and enable the **Gmail API**.
2. In **Google Auth Platform**, configure **Branding**, **Audience**, and **Data Access**. For an External app in Testing, add the Gmail account you will use as a test user. PingMe requests `https://www.googleapis.com/auth/gmail.readonly`, a restricted scope that can read mailbox resources. PingMe queries the inbox and does not change messages.
3. In **Clients**, create an OAuth client of type **Desktop app** and download its JSON. Keep the download outside the repository.
4. In PingMe, choose **Settings → Import Google OAuth file**, then **Connect Gmail**. Complete consent in your browser.

Google Workspace policies and OAuth verification requirements depend on your project and audience. An External project in Testing can issue refresh tokens that expire after seven days for Gmail access. Reconnect if authorization expires or is revoked. [Google desktop OAuth setup](https://developers.google.com/workspace/gmail/api/quickstart/go) · [Gmail scopes](https://developers.google.com/workspace/gmail/api/auth/scopes) · [Token expiration](https://developers.google.com/identity/protocols/oauth2#expiration)

## Choose an AI provider

**Ollama (default).** Install Ollama using its macOS instructions. Start it, disable its cloud features, and install a local chat model yourself. In PingMe, select **Ollama**, use the default address `http://127.0.0.1:11434` or another loopback endpoint, refresh installed models, and choose **Test connection**. PingMe does not download models. [Install Ollama](https://docs.ollama.com/macos) · [Disable Ollama cloud features](https://docs.ollama.com/faq#how-do-i-disable-ollamas-cloud-features)

**OpenAI (optional).** Select **OpenAI**, enter a model that supports Structured Outputs, save your API key in Settings, and enable **OpenAI cloud classification**. The connection test checks model access. During monitoring, classification sends email excerpts and rule conditions to OpenAI and may incur charges. [Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs)

## Set up notifications and rules

1. Enable **Mac notifications** and grant permission when prompted.
2. For optional **Twilio SMS**, enable the channel and save your account SID, auth token, SMS-capable sender number, and destination number. Use international `+` format. Twilio receives destination information and a generic alert. Charges may apply. [Twilio setup](https://www.twilio.com/docs/messaging/quickstart)
3. In **Rules**, name a rule, describe what should match and what should be ignored, and choose its notification channels. For example, “Notify me when someone asks me to confirm a workshop booking. Ignore promotions and newsletters.”
4. Use **Test rules** with synthetic sender, subject, and body. It uses the selected AI provider without writing Activity or sending notifications. Finish setup in **Overview**, then start monitoring.

## Screenshots

<table>
  <tr>
    <td align="center">
      <b>Overview</b><br>
      <img src="assets/screenshots/overview.png"
           width="420" alt="PingMe Overview">
    </td>
    <td align="center">
      <b>Natural Language Rules</b><br>
      <img src="assets/screenshots/rules.png"
           width="420" alt="PingMe Rules">
    </td>
  </tr>
  <tr>
    <td align="center">
      <b>Activity History</b><br>
      <img src="assets/screenshots/activity.png"
           width="420" alt="PingMe Activity">
    </td>
    <td align="center">
      <b>Provider Settings</b><br>
      <img src="assets/screenshots/settings.png"
           width="420" alt="PingMe Settings">
    </td>
  </tr>
</table>

### Native macOS Notifications

Receive desktop notifications when an email
matches your natural-language rules.

<p align="center">
  <img src="assets/screenshots/notification.png"
       width="450" alt="PingMe Notification">
</p>

## Privacy and security

Credentials stay in macOS Keychain. Settings, rules, scan state, and Activity live in `~/Library/Application Support/PingMe`. Evidence retention is opt-in. You can hide subject and rule-name previews in native notifications. Ollama is restricted to loopback, OpenAI requires explicit consent, and provider failures never trigger cloud fallback. [Privacy and data flows](PRIVACY.md) · [Security and reporting](SECURITY.md)

## Troubleshooting

| Symptom                                             | What to check                                                                                                                                                                                                                                                                                                        |
| --------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| The app reports **Submitted** but no banner appears | Quit all running copies and launch from **Applications**. Check the alert style for PingMe in **System Settings → Notifications** and whether Focus silences it. Run **Send Test Notification** in PingMe Settings. Submission confirms macOS accepted the request. A visible banner depends on system presentation. |
| Keychain prompts after rebuilding                   | Local rebuilds change the ad hoc signature. macOS may ask again whether PingMe can access existing items. Verify you launched the expected build before approving access. The installer leaves Keychain items in place.                                                                                              |
| Gmail stops connecting                              | Check that the desktop client, Gmail API, and test-user configuration are correct. If authorization expired or was revoked, disconnect and reconnect.                                                                                                                                                                |
| Ollama connection or model test fails               | Start your trusted local Ollama server, confirm its loopback address, install a compatible local model, and refresh the model list.                                                                                                                                                                                  |
| SwiftPM cannot load `Testing`                       | Follow the [Command Line Tools test instructions](CONTRIBUTING.md#run-tests).                                                                                                                                                                                                                                        |

## Known limitations

- Classification quality varies by model and rule. Relevant messages can be missed, and a real excerpt can still be irrelevant to the rule.
- A provider can accept a notification and then time out before PingMe records acceptance. A retry can deliver a duplicate.
- Apple Silicon was verified on the development Mac. macOS 14 runtime and Intel compatibility remain unverified. Optional paid workflows were not fully live-tested.
- v0.1.0 is a local source build with ad hoc signing. Developer ID signing, notarization, and prebuilt distribution are outside this release.

## Contribute

See [CONTRIBUTING.md](CONTRIBUTING.md) for build and test commands and provider extension points. Start with the [architecture](docs/ARCHITECTURE.md), [roadmap](docs/ROADMAP.md), or [changelog](CHANGELOG.md).

## License

[MIT](LICENSE) · An open-source project by Doko Technologies.

# PingMe

PingMe is a native Mac app that watches Gmail for emails that match your plain-language rules. The starter rules cover interview invitations, interview scheduling updates, and hiring assessments. Matches appear in Activity. You can also receive a Mac notification or an SMS. Choose System, Light, or Dark under **Settings → Appearance**. Use the menu bar to check the inbox or pause monitoring after closing the window.

Your inbox. Your AI. Your rules. An open-source project by Doko Technologies. [Brand assets](branding/README.md)

## Install on Mac

PingMe requires macOS 14 or later. To build it from this repository, use a Mac with Xcode Command Line Tools and Swift 5.9 or newer.

```sh
./mac/build.sh
./mac/install.sh
open /Applications/PingMe.app
```

The recommended location is `/Applications/PingMe.app`. The installer refuses to continue while PingMe is running and asks before replacing an existing copy. Quit with Command+Q or **Quit PingMe** in the menu bar. The installer replaces only the app bundle, leaving Keychain items and the settings, rules, and activity history in `~/Library/Application Support/PingMe` intact. It runs without sudo. If your account cannot write to Applications, ask an administrator or drag `dist/PingMe.app` into Applications using Finder.

The build is for the architecture of the Mac that compiled it. It is signed for local use by default. Wider distribution requires a Developer ID build and notarization. The installed Mac app has no Python dependency.

## Connect Gmail and set up alerts

1. In Google Cloud, enable the Gmail API and create a **Desktop app** OAuth client. Add your Gmail account as a test user if your OAuth app is in testing mode. Download the OAuth JSON file. [Gmail setup guide](https://developers.google.com/workspace/gmail/api/quickstart/python)
2. Open **Settings** in PingMe, use **Import Google OAuth file**, then click **Connect Gmail**. Finish signing in through your browser. PingMe requests read-only access. Keep the OAuth download outside the repository. Import it at runtime for each installation.
3. Choose an **AI provider** in **Settings**. New installations start with Ollama. Upgrades retain the existing OpenAI choice and any saved cloud consent.
   - **Ollama** uses `http://127.0.0.1:11434` by default. Start your own Ollama server with cloud features disabled and install a local chat model in Ollama. Click **Refresh installed models**, select the model, and use **Test connection** to run a synthetic email check. PingMe accepts loopback addresses only. [Ollama local setup and cloud settings](https://docs.ollama.com/faq#how-do-i-disable-ollamas-cloud-features)
   - **OpenAI** uses a Keychain API key and the model you enter. Enable **OpenAI cloud classification** and use a model that supports Structured Outputs. **Test connection** checks model access without running inference. [OpenAI model access endpoint](https://developers.openai.com/api/reference/resources/models/methods/retrieve)
   - Choose Mac notifications and optionally enable Twilio SMS. Preferences save as you change them. Use **Save API key** or **Save SMS credentials** after entering the corresponding credentials. SMS requires a Twilio account SID, auth token, and SMS-capable number. Use international `+` format for both numbers. [Twilio SMS quickstart](https://www.twilio.com/docs/messaging/quickstart)
4. In **Rules**, give each rule a name, describe its conditions and any exclusions, then choose its channels. Use the rule toggle to pause individual rules or **Test rules** to check a synthetic email. The test uses the selected classifier, displays verified evidence and any explicit deadline, and does not send notifications or update scan history. Follow the **Overview** checklist, then click **Start monitoring** when ready. The default first scan looks back 10 minutes. Later scans check every minute by default. Adjust the polling interval under Background monitoring. Use **Check inbox now** in Overview or the menu bar for an immediate pass.

You can close the window and reopen it from the Dock. PingMe keeps monitoring while the Mac is awake and you are signed in. **Open PingMe at login** starts the app after you sign in. **Pause** or quitting the app stops monitoring. The next run catches up with inbox messages since the last successful scan. Gmail testing-mode authorization can expire and require reconnecting. [Google OAuth token expiration](https://developers.google.com/identity/protocols/oauth2#expiration)

If Activity shows a Mac notification as **Submitted** and no banner appeared, quit PingMe and launch the installed copy from **Finder → Applications**. During release testing, installing and launching from Applications restored banners on the affected Mac. The underlying macOS registration issue remains unconfirmed.

In **System Settings → Notifications → PingMe**, allow notifications and choose **Banners** or **Alerts**. Check whether Focus is silencing them. Then use **Settings → Notifications → Send Test Notification** in PingMe. This sends a generic alert without Gmail, AI, or rules. Compare the displayed authorization and delivery status with what actually appears on screen or in Notification Center.

When OpenAI is enabled, PingMe sends enabled rule conditions and IDs, the sender and subject, and up to 12,000 characters of available message text to OpenAI. Ollama receives the same fields on the local server. Attachments are excluded. If the selected provider fails, PingMe backs off and retries without switching providers. Matches share one submission per enabled channel. Enable local evidence and deadline retention in **Settings → Privacy** if you want to inspect them in Activity. The **Show rule names in Mac notifications** option is off by default. SMS stays generic. The imported Google desktop client, Google refresh token, OpenAI key, and Twilio credentials are stored in Keychain. Earlier native versions stored imported Google client data in settings. PingMe verifies the migrated Keychain data before replacing the plaintext settings. Existing OpenAI users keep prior explicit cloud consent. Users with only a saved key still need to grant consent. If your previous build only loaded a bundled OAuth file, disconnect, import your Google desktop OAuth file, and reconnect. Rules, scan progress, and recent matches are stored in `~/Library/Application Support/PingMe`. Disconnecting removes the local Gmail refresh token. You can revoke access through your Google Account.

## Development

Use Swift 6 or newer for the offline Swift Testing suite. With full Xcode selected, use the same command as macOS CI:

```sh
xcrun swift test --build-system native --disable-xctest
```

With standalone Apple Command Line Tools and Swift 6.4, the native build can miss the bundled `Testing.framework`. Pass the framework directory to the compiler and add it to the test executable's runtime search path:

```sh
frameworks="$(xcode-select -p)/Library/Developer/Frameworks"
xcrun swift test --build-system native --disable-xctest \
  -Xswiftc -F"$frameworks" -Xlinker -rpath -Xlinker "$frameworks"
```

This workaround requires `Testing.framework` to be installed at that path. The default Swift Build backend can fail to initialize on this CLT setup with `Unknown error parsing property list`, before compiling PingMe. The native fallback is deprecated in Swift 6.4. [SwiftPM 6.4 release notes](https://docs.swift.org/latest/documentation/packagemanagerdocs/6.4/) · [SwiftPM initialization issue](https://github.com/swiftlang/swift-package-manager/issues/10561)

The offline tests use synthetic messages, fake credential storage, and mocked HTTP responses. See the [architecture](docs/ARCHITECTURE.md) and [roadmap](docs/ROADMAP.md) for provider boundaries and remaining work.

### Local Ollama evaluation

Use a trusted local Ollama instance with cloud features disabled and a chat model you have already installed. From the repository root:

```sh
./scripts/evaluate.sh qwen2.5:3b
```

The script uses `swiftc` and the active Apple Command Line Tools or Xcode toolchain. It does not require SwiftPM, `Testing.framework`, or full Xcode. Set `PINGME_EVAL_OLLAMA_ADDRESS` if your loopback server uses a different address or port. It defaults to `http://127.0.0.1:11434`. The evaluator sends only the repository's synthetic cases and never installs or downloads models.

The default suite is the unchanged 10-case baseline. Set `PINGME_EVAL_DATASET=expanded` for 50 further cases or `PINGME_EVAL_DATASET=holdout` for 15 separate cases. Keep holdout results separate when tuning the prompt. Set `PINGME_EVAL_TRACE=1` to print JSON-escaped raw replies for these synthetic cases. Normal runs print only expected and actual rule labels plus any validation or provider error.

Batch is the default. Run each model and strategy against the same dataset to compare them:

```sh
for model in qwen2.5:3b qwen2.5:7b; do
  for strategy in batch independent; do
    PINGME_EVAL_STRATEGY="$strategy" ./scripts/evaluate.sh "$model"
  done
done
```

Independent mode submits one request per enabled rule and awaits each reply before the next request. Both evaluation strategies use the same evidence-only prompt clarification for comparison. The app keeps its existing production prompt and batch behavior.

The report includes the case count, rule-level true and false positives and negatives, precision, recall, F1, invalid responses, provider failures, average inference latency, total inference requests, average latency per email and rule, and total evaluation duration. Metric pairs use enabled rules only. Invalid responses and provider failures count missed expected matches as false negatives. A partially valid response receives credit for its verified matches and known negatives. Unresolved rules receive no true-negative credit. Average latency is wall-clock time for completed classifications, including Ollama's model preflight and any retry. It excludes provider failures and compilation. The inference request count includes each `/api/chat` attempt, including schema fallbacks, and excludes model preflights. Per-email latency includes all attempts, and per-rule latency divides that time by the number of enabled rule/email pairs. Batch per-rule latency is therefore amortized. Mismatches show expected and actual rule names. Failed requests show an error in place of a prediction.

## Legacy command-line prototype

The original Python watcher is preserved for reference. It runs independently and uses its own settings, plaintext token file, and scan history. The macOS app does not read or migrate its files.

### Set up

1. On a Mac with Python 3.10 or newer, run these commands from this folder.

   ```sh
   python3 -m venv .venv
   source .venv/bin/activate
   python -m pip install -r requirements.txt
   ```

2. Follow the [Gmail Python quickstart](https://developers.google.com/workspace/gmail/api/quickstart/python) to enable the Gmail API and create a **Desktop app** OAuth client. If the Google OAuth app is in testing mode, add your Gmail address as a test user. Save the downloaded client file here as `credentials.json`. PingMe opens Google's sign-in page on the first run and requests read-only Gmail access.
3. Set `OPENAI_API_KEY` in your shell. The default model is `gpt-5-mini`. You can set `OPENAI_MODEL` to another model that supports Structured Outputs. [OpenAI Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs)
4. To enable SMS, set the four variables below using your Twilio credentials, SMS-capable Twilio number, and your own phone number in international format. With a trial account, you may need to verify the recipient in Twilio. [Twilio SMS quickstart](https://www.twilio.com/docs/messaging/quickstart)

   ```sh
   export TWILIO_ACCOUNT_SID='your-account-sid'
   export TWILIO_AUTH_TOKEN='your-auth-token'
   export TWILIO_FROM='+15551234567'
   export PINGME_SMS_TO='+15557654321'
   ```

   You can save the export statements locally in `.env` and load them with `source .env` before running PingMe. Keep the credentials and tokens private.

### Run

```sh
python pingme.py --once
python pingme.py
```

The first command runs one scan and can send alerts. The second keeps watching until you stop it with Ctrl+C. By default, PingMe checks about once a minute and looks back 10 minutes on the first scan for an account. You can adjust these with `--interval` (seconds) and `--lookback` (minutes). Keep the process running and the Mac awake for timely alerts. If a desktop alert does not appear, check macOS notification settings for Script Editor, which is the sender used by `osascript`.

Copy the public starter `rules.json` to the ignored `rules.local.json`, edit the copy, and run the prototype with `--rules rules.local.json`. Restart it after changing rules. Rule changes apply to emails PingMe has yet to classify. To test a rule, send a new sample email to your Gmail account, leave it in your inbox, and run `python pingme.py --once`.

### Email data and delivery

PingMe sends the subject, sender, and up to 12,000 characters of body text from each scanned email to the OpenAI API for classification. It does not send attachments to the model or include email contents in SMS. OpenAI and Twilio usage can incur charges.

PingMe stores the Gmail OAuth token, processed message IDs, and pending notification data locally in `.pingme/`. It records successful submissions per alert channel to avoid repeats during regular scans and retries failures on subsequent scans. A crash or network timeout after a provider accepts a request can result in a duplicate. SMS submission to Twilio does not confirm carrier delivery.

# PingMe

PingMe is a native Mac app that watches Gmail for emails that match your plain-language rules. The starter rules cover interview invitations, interview scheduling updates, and hiring assessments. Matches appear in Activity. You can also receive a Mac notification or an SMS.

## Install on Mac

PingMe requires macOS 14 or later. To build it from this repository, use a Mac with Xcode Command Line Tools and Swift 5.9 or newer.

```sh
./mac/build.sh
```

Open `dist/PingMe.app` or drag it to Applications first. The build is for the architecture of the Mac that compiled it. It is signed for local use by default. Wider distribution requires a Developer ID build and notarization. The installed Mac app has no Python dependency.

## Connect Gmail and set up alerts

1. In Google Cloud, enable the Gmail API and create a **Desktop app** OAuth client. Add your Gmail account as a test user if your OAuth app is in testing mode. Download the OAuth JSON file. [Gmail setup guide](https://developers.google.com/workspace/gmail/api/quickstart/python)
2. Open **Settings** in PingMe, use **Import Google OAuth file**, then click **Connect Gmail**. Finish signing in through your browser. PingMe requests read-only access. Keep the OAuth download outside the repository. Import it at runtime for each installation.
3. Choose an **AI provider** in **Settings**. New installations start with Ollama. Upgrades retain the existing OpenAI choice and any saved cloud consent.
   - **Ollama** uses `http://127.0.0.1:11434` by default. Start your own Ollama server with cloud features disabled and install a local chat model in Ollama. Click **Refresh installed models**, select the model, and use **Test connection** to run a synthetic email check. PingMe accepts loopback addresses only. [Ollama local setup and cloud settings](https://docs.ollama.com/faq#how-do-i-disable-ollamas-cloud-features)
   - **OpenAI** uses a Keychain API key and the model you enter. Enable **OpenAI cloud classification** and use a model that supports Structured Outputs. **Test connection** checks model access without running inference. [OpenAI model access endpoint](https://developers.openai.com/api/reference/resources/models/methods/retrieve)
   - Choose Mac notifications and optionally enable Twilio SMS. Preferences save as you change them. Use **Save credentials** after entering a provider key or Twilio credentials. SMS requires a Twilio account SID, auth token, and SMS-capable number. Use international `+` format for both numbers. [Twilio SMS quickstart](https://www.twilio.com/docs/messaging/quickstart)
4. Use the **Rules** tab to add, edit, or delete rules. Click **Start monitoring**. The default first scan looks back 10 minutes. Later scans check every minute by default. Adjust the polling interval under Background monitoring. Use **Check now** on the **Activity** tab to trigger a scan while monitoring is enabled.

You can close the window and reopen it from the Dock. PingMe keeps monitoring while the Mac is awake and you are signed in. **Open PingMe at login** starts the app after you sign in. **Pause** or quitting the app stops monitoring. The next run catches up with inbox messages since the last successful scan. Gmail testing-mode authorization can expire and require reconnecting. [Google OAuth token expiration](https://developers.google.com/identity/protocols/oauth2#expiration)

When OpenAI is enabled, PingMe sends your rules, the sender and subject, and up to 12,000 characters of available message text to OpenAI. Ollama receives the same fields on the local server. Attachments are excluded. If the selected provider fails, PingMe backs off and retries without switching providers. The SMS says “PingMe: Important email. Check your Gmail.” The imported Google desktop client, Google refresh token, OpenAI key, and Twilio credentials are stored in Keychain. Earlier native versions stored imported Google client data in settings. PingMe verifies the migrated Keychain data before replacing the plaintext settings. Existing OpenAI users keep prior explicit cloud consent. Users with only a saved key still need to grant consent. If your previous build only loaded a bundled OAuth file, disconnect, import your Google desktop OAuth file, and reconnect. Rules, scan progress, and recent matches are stored in `~/Library/Application Support/PingMe`. Disconnecting removes the local Gmail refresh token. You can revoke access through your Google Account.

## Development

With Swift 6 or newer, run the Swift package and adapter tests with `xcrun swift test --build-system native --disable-xctest`. The tests use synthetic messages, fake credential storage, and mocked HTTP responses. The [architecture](docs/ARCHITECTURE.md) describes provider boundaries and the [roadmap](docs/ROADMAP.md) tracks the remaining work.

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

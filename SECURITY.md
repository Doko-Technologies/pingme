# Security policy

The supported implementation is the native macOS app. v0.1.0 is a source release. Local builds use an ad hoc signature, and rebuilding may prompt macOS to authorize access to existing Keychain items again. Verify the app you launched before approving a Keychain request.

PingMe uses read-only Gmail access, a loopback OAuth callback with PKCE and state verification, and Keychain credential storage. It restricts Ollama endpoints to loopback, blocks provider HTTP redirects, requires consent for OpenAI, and keeps SMS optional. Email is untrusted data. The classifier cannot choose providers or notification destinations, and returned evidence is validated against the email excerpt. These checks cannot guarantee semantic accuracy or visible notification delivery. [Privacy and credential removal](PRIVACY.md)

## Report a vulnerability

Use GitHub's **Security → Report a vulnerability** if private vulnerability reporting is enabled for this repository. Maintainers need to enable and confirm that channel before release. If the option is unavailable, wait for a maintainer-configured private channel before sharing vulnerability details. Public issues are for non-sensitive bugs and feature requests. [GitHub private reporting instructions](https://docs.github.com/en/code-security/how-tos/report-and-fix-vulnerabilities/report-privately)

Include the affected commit or version, macOS version, impact, and reproducible steps with synthetic data. Remove credentials, tokens, personal rules, private email, and sensitive screenshots. If a credential was exposed, revoke or rotate it through the provider promptly.

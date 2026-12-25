# Privacy Policy — Stelafen

Stelafen is designed with a **zero-PII, local-first architecture**.

- **No Accounts & No Telemetry:** Stelafen does not require user accounts, does not embed third-party analytics or advertising SDKs, and does not track users across apps or websites.
- **API Key Storage:** Any AI API keys you add are stored primarily in your local macOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) and are never transmitted to CrispVane Labs. On ad-hoc signed local test builds where macOS Keychain entitlements are unavailable, Stelafen falls back to an owner-only (`0600`) AES-GCM encrypted file inside its App Sandbox container; once Keychain storage succeeds, any fallback copy is deleted.
- **Explicit Third-Party AI Consent & Data Minimization:** Third-party AI sharing is **off by default**. When you explicitly opt in, Stelafen sends only chess positions (FEN), move notation/durations/quality, and Country/Year prompts directly over HTTPS (redirects disabled) to your chosen provider (Google Gemini, OpenAI, Anthropic, Groq, or OpenRouter). Calendar dates, wall-clock timestamps, and city/timezone codes remain strictly local. You may revoke consent or play completely offline at any time.
- **Local Match Reports & Piece Images:** Match reports and generated piece images are saved strictly to the app's sandboxed Documents container or a folder you explicitly authorize via macOS Security-Scoped Bookmarks.

Full documentation and privacy notices are published at https://crispvanelabs.com.

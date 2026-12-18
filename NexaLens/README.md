# Nexa Lens 0.1.10 Test 10
RootHide iOS 16. Scan Screen sends one screenshot to Claude (Anthropic Messages API) and shows an organized report instead of raw OCR text: screen type, status bar, wallpaper, notifications, widgets, folders, apps by grid row, dock, notification badges, grouped on-screen content and anything unreadable.

- Capture is the normal UIKit screen image, taken only when you tap Scan Screen. It is downscaled (long edge 1568 px), encoded as JPEG in memory, sent once and never written to disk. Explain, Summarize, Translate and Draft Reply reuse the last scan until the panel is closed or the phone locks.
- The API key and model live in the Keychain under new `anthropic-*` accounts. A previously saved OpenAI key is never sent to Anthropic; Remove saved API key also deletes it.
- Structured output uses a forced `report_screen` tool call, so the report needs no text parsing. Default model: `claude-sonnet-5-5` (editable in Settings).
- Requests still run through the signed request-only worker, which verifies that SpringBoard launched it. No key, screenshot or response text is logged.
- Auto Chat is unchanged and still sends text only.

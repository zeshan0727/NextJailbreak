# Nexa Lens Test 9 — Auto Chat
Experimental RootHide iOS 16 workflow. In WhatsApp or WhatsApp Business, open a single conversation, leave the English keyboard visible and composer empty, then open Nexa Lens via Quick Float Folders and select Auto Chat. Use a light composer theme for this test. No WhatsApp API, application hooks, screenshot upload, or clipboard changes are used.

- Capture is in memory only; Vision extracts text and bounding boxes. Require a readable chat header, keyboard labels, white composer, and a round right-side control.
- Identify the latest visible timestamp by vertical position and use message geometry to distinguish incoming / outgoing. Uncertain direction is skipped.
- Confirm incoming message twice; send only that message and timestamp to the saved AI worker. Reply must fit a short ASCII line.
- Recheck app, chat title, message and empty composer before typing. HID input from NextAgent 0.7.19 is embedded. Check exact composer text, unchanged conversation and changed right-side icon twice before tapping. Confirm outgoing message and empty composer afterward. Never retry a questionable send.
- Hit the AUTO indicator to stop, or reopen Nexa Lens. Lock, app switch, changed header/layout, hidden keyboard, nonempty composer, OCR failure or expired session stop the session. The session expires after 15 minutes or 20 confirmed replies. No background chat scanning, persistent session, or image upload.
- Use with a test conversation first; on-device OCR and HID behavior need physical-device testing. The first version supports the English keyboard and light composer; other layouts are not assumed safe. The screen-only method cannot provide definitive recipient/message IDs or guarantee recognition for all chats. If a stop occurs after typing, inspect the unsent composer before restarting.

Suggested tests: latest incoming (reply once); latest outgoing (no reply); identical screen (no duplicate); switch chat during AI wait (stop); lock during typing (stop); manually populate composer (stop); unsupported layout (stop); API failure (stop); no confirmed outgoing message (stop without retry).

Test 9 fixes false conversation-header changes: primary title only, changing presence labels ignored, whitespace/case normalized, and possible single-character OCR errors on long names checked against the local glyph image. A mismatched or missing title is retried up to five readings before stopping; no input is sent while it is uncertain. Test with online/typing/last-seen changes and actual chat switches. No title or title image is uploaded.

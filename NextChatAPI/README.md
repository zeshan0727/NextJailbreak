# Next Chat API 1.0.0 (1)

Personal native iOS 16+ test client. No WebKit, web wrapper or ChatGPT session token. Separate bundle identifier from the original Next Chat.

## Setup
Install the ad-hoc signed IPA using the user's existing TrollStore installation. Enter your own OpenAI API key in Settings. API requests use the Responses API, including optional web search. Model IDs are editable; choose a model available to your account. API usage has separate billing from ChatGPT. Do not distribute an app with bundled keys; no keys are included. This is a personal BYOK client, not a production multi-user credential architecture.

GitHub Work uses an expiring fine-grained token scoped to the selected repository. For read-only work use contents and actions read. For intentional file changes use contents write, workflow permission if required, and actions write for workflow dispatch. Only the configured branch is used. Work reads files and returns them to the model. Review each proposed full-file write or dispatch before approval. main/master writes are blocked; use a development branch. GitHub can enforce more branch protections. No arbitrary shell execution or automatic deployment.

History and project groupings are local to this app. Text/code/CSV attachments are supported (60 KB). Binary documents, images, PDF/Office generation, background jobs, terminal execution and existing ChatGPT history import are not included. A tool loop allows up to six model requests; the output token limit applies per response, not to a complete multi-step task. Stopping does not guarantee cancellation or reversal of a server-side operation. API-key auth tests do not prove that the selected model is enabled. Real account calls and installation must be tested on the user's iPhone.

# PromptFloat

PromptFloat is a native macOS menu-bar utility for running reusable AI prompts from a small floating composer. It uses SwiftUI and AppKit and ships as a standalone `.app` inside a DMG.

The build is universal: one app supports both Apple Silicon and Intel Macs running macOS 14 or newer.

## What it includes

- Always-on-top translucent composer, toggled with **Control–Option–Space**
- Compact, resizable chat window that remembers its last size and reopens 120 px above the bottom of the screen
- Text-only prompt tabs live inside the composer for easier reach; right-click a tab to edit its name and AI instructions in place
- Prompt tabs keep their complete names and scroll horizontally instead of truncating with ellipses
- Settings is available directly after the final prompt tab
- Save multiple AI response languages in Settings, then switch the active language from compact codes beside the gear
- User-created tabs, each with its own name and AI instructions
- OpenAI Responses API with GPT-5.6 Sol, Terra, and Luna choices
- Anthropic Messages API with Claude Sonnet 5, Opus 5, and Haiku 4.5
- Groq Chat Completions API with Qwen 3.6 Vision, GPT-OSS 120B, and GPT-OSS 20B
- Gemini 2.5 Flash through the fixed `gemini.wetek.dev` endpoint
- Image attachment by file picker, menu, or direct clipboard paste
- Sent text and image attachments move immediately into chat and clear from the composer
- Attachment and Send controls sit together at the right edge of the input
- **Control–N** clears messages, errors, attachments, and any active draft immediately to start a clean conversation
- Starting a new conversation cancels the active network request instead of leaving it running in the background
- Visible hover feedback on composer buttons, tabs, and editable fields
- Neutral input focus styling with no blue focus border; the visible panel edge is also the native resize edge
- Separate OpenAI, Anthropic, Groq, and Gemini API keys stored in macOS Keychain
- Full in-memory conversation history with both user messages and AI responses; **Control–N** starts a fresh conversation
- Copy controls on both sent and received messages
- Send any message directly to another prompt tab from its message actions; attached images are preserved and the target AI runs immediately
- The active response language is included as an explicit requirement in every provider request
- Rich Markdown results with headings, emphasis, lists, quotes, links, and code blocks
- Long inputs and responses remain complete; very large results use a lightweight single-block renderer to prevent UI freezes
- Pasted images are downsampled once and their previews are cached to control CPU and memory use
- Prompt, provider, model, and response-language selections are validated and persist consistently across launches
- Semantic left-to-right and right-to-left layout for English, Persian, Arabic, Hebrew, and mixed conversations, including Markdown lists and response headers
- **Return** to send and **Shift–Return** to insert a new line
- Menu-bar access with no Dock clutter

## Build and run

Requires macOS 14 or newer and Xcode command-line tools.

```sh
./build_app.sh
open Build/PromptFloat.app
```

Open **Settings** from the menu-bar icon or the composer gear, choose a provider, and save its API key. PromptFloat sends requests directly from the Mac to the selected provider (`api.openai.com`, `api.anthropic.com`, `api.groq.com`, or `gemini.wetek.dev`); there is no additional PromptFloat server.

All listed OpenAI, Claude, and Gemini models accept image input. On Groq, select **Qwen 3.6 27B** when attaching images; the GPT-OSS options are text-only.

## Build the DMG

```sh
./build.sh
```

The distributable is written to `outputs/PromptFloat.dmg`. The default build is ad-hoc signed for local testing. For distribution to other Macs, export a Developer ID Application identity first:

```sh
PROMPTFLOAT_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build_dmg.sh
```

Apple notarization is still required for a warning-free public download. Submit the finished DMG with `xcrun notarytool`, then staple the ticket with `xcrun stapler staple outputs/PromptFloat.dmg`.

## Tests

```sh
CLANG_MODULE_CACHE_PATH="$PWD/work/clang-module-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/work/swiftpm-module-cache" \
swift test --disable-sandbox
```

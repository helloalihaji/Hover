# Hover

**A floating AI composer for the macOS menu bar.** Press `⌃ ⌥ Space` anywhere to open it, pick a prompt tab, and get an answer from OpenAI, Claude, Groq or Gemini. Hover also includes an offline English ↔ Persian dictionary.

![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)
![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey.svg)
![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg)

Hover is a native SwiftUI + AppKit app that lives in the menu bar and has no Dock icon. It opens a small translucent window that stays on top of other windows. You write or paste text, or attach an image, then choose a prompt tab such as *Ask*, *Simplify*, *Polish* or *Summarize*, or one you made yourself. The request goes straight from your Mac to the AI provider you picked, and the answer appears as formatted Markdown. Hover has no server of its own.

---

## Table of contents

- [Features](#features)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Build from source](#build-from-source)
- [Getting started](#getting-started)
- [Usage and shortcuts](#usage-and-shortcuts)
- [Settings](#settings)
- [Supported providers and models](#supported-providers-and-models)
- [Offline dictionary](#offline-dictionary)
- [Project structure](#project-structure)
- [Tests](#tests)
- [Troubleshooting](#troubleshooting)
- [Privacy](#privacy)
- [Uninstall](#uninstall)
- [About the name](#about-the-name)
- [License](#license)

---

## Features

**Composer and window**

- A translucent composer that stays on top of other windows. `⌃ ⌥ Space` shows or hides it from any app.
- A small window you can resize. It remembers its last size and opens 120 px above the bottom of the screen.
- **Reset Window Size & Position** (`⌘ ⌥ 0`) restores the default size and position; double-clicking the window edge does the same.
- `Return` sends; `Shift + Return` adds a new line.
- You can attach images from a file picker, from the menu, or by pasting from the clipboard (`⌘V`). Pasted images are downsampled once and their previews cached, so they don't use much CPU or memory.
- When you send, your text and images move into the chat right away and the composer is cleared.
- The Attach and Send buttons sit together at the right edge of the input.
- Buttons, tabs and fields react visibly when you hover over them. Text fields show a neutral focus style with no blue ring, and the visible edge of the window is also where you drag to resize it.

**Prompt tabs**

- Four default tabs: **Ask**, **Simplify**, **Polish**, **Summarize**. You can add your own, each with a name, an icon and AI instructions.
- Tabs sit inside the composer. Right-click a tab to edit its name and instructions right there.
- Long tab names are shown in full; the tab row scrolls sideways instead of cutting names short.
- The Settings button comes right after the last tab.
- In **Settings → Prompts** you can add, reorder, edit and delete tabs, or reset them to the four defaults.
- **Send to another tab:** any message can be sent to a different prompt tab from its actions. Attached images go with it and that tab's AI runs immediately.

**Conversations and output**

- The full conversation, both your messages and the AI's replies, is kept in memory.
- Every message, sent or received, has a copy button.
- Replies are formatted Markdown: headings, emphasis, lists, quotes, links and code blocks.
- Long inputs and replies are never cut. Very large replies switch to a simpler single-block view so the app doesn't freeze.
- Text is laid out left-to-right or right-to-left by content, which works for English, Persian, Arabic, Hebrew and mixed conversations, including Markdown lists and reply headers.
- `⌃N` starts a new conversation. It clears messages, errors, attachments and the current draft, and cancels any request still in progress.

**Response languages**

- In **Settings → Response Languages**, choose one or more of 15 languages: English, Persian, Vietnamese, Spanish, French, German, Arabic, Chinese (Simplified), Japanese, Korean, Russian, Portuguese, Turkish, Italian and Hindi.
- The languages you pick appear as short codes in the composer, for example `EN`, `FA`, `VI`. Click a code, or scroll over the row, to switch.
- The active language is added to every request as an explicit requirement. It overrides the language of your input, while code, identifiers, URLs and product names stay untranslated.

**Providers**

- Four providers: **OpenAI** (Responses API), **Claude** (Anthropic Messages API), **Groq** (Chat Completions API), and **Gemini** through the fixed `gemini.wetek.dev` endpoint. See [Supported providers and models](#supported-providers-and-models).
- Each provider has its own API key, stored in the **macOS Keychain**.
- Your choice of tab, provider, model and response language is checked on load and kept between launches.

**Offline dictionary**

- A **Dictionary** tab looks up English and Persian words in a local SQLite database, with no network access and no API key. It matches as you type and tolerates spelling mistakes. See [Offline dictionary](#offline-dictionary).

**Sound and feel**

- Optional interaction sounds, synthesized live in Swift with the Cuelume palettes, plus haptic feedback on supported trackpads.
- Four sound themes: **Default**, **Mech**, **Bubble** and **Press**. The volume is adjustable.
- Animations respect the system **Reduce Motion** setting.

## How it works

```text
           ⌃ ⌥ Space (Carbon RegisterEventHotKey)
                      │
                      ▼
 ┌──────────────── Hover panel (AppKit NSPanel + SwiftUI) ────────────────┐
 │  ComposerView ── prompt tabs · Dictionary tab · language pills · input  │
 │        │                                       │                        │
 │        ▼                                       ▼                        │
 │   AppState (prompts, provider, model,    DictionaryEngine ── SQLite     │
 │   languages, conversation, attachments)  (Resources/dictionary.sqlite)  │
 │        │                                                                │
 │        ▼                                                                │
 │   AIClient ── builds provider-specific request:                         │
 │        tab instructions + output contract + response-language rule      │
 └────────┼────────────────────────────────────────────────────────────────┘
          │ HTTPS, directly from your Mac (key read from macOS Keychain)
          ▼
  api.openai.com  ·  api.anthropic.com  ·  api.groq.com  ·  gemini.wetek.dev
```

Each request combines three things:

- the selected tab's instructions
- a fixed "output contract" telling the model to return only the final result, with no visible reasoning and no `<think>` tags
- the response-language rule, if a language is active

`AIClient` then turns the provider's reply into plain text. If a model returns reasoning blocks such as `<think>`, `<analysis>` or `<reasoning>`, they are removed.

## Requirements

| Requirement | Details |
| --- | --- |
| macOS | 14.0 (Sonoma) or later (`platforms: [.macOS(.v14)]`, `LSMinimumSystemVersion` 14.0) |
| Hardware | Apple Silicon or Intel. `build_app.sh` produces one universal binary (`arm64` + `x86_64`). |
| Toolchain | Xcode or Xcode Command Line Tools with Swift 6 (`swift-tools-version: 6.0`). The target compiles in Swift 5 language mode. |
| API keys | At least one key for OpenAI, Anthropic, Groq or the Gemini (Wetek) endpoint. The dictionary needs no key. |
| Optional | Python 3, to build the offline dictionary database |

## Build from source

```sh
git clone https://github.com/helloalihaji/Hover.git
cd Hover
./build_app.sh
open Build/Hover.app
```

`build_app.sh` does the following:

1. Builds the `PromptFloat` SwiftPM target in release mode twice, for `arm64-apple-macosx14.0` and for `x86_64-apple-macosx14.0`, and joins the two with `lipo` into `Build/Hover.app/Contents/MacOS/Hover`.
2. Copies `Packaging/Info.plist` into the bundle and builds `AppIcon.icns` with `Scripts/make_icon.swift` and `Scripts/make_icns.swift`.
3. Copies `Resources/dictionary.sqlite` into the bundle **if it exists**. See [Offline dictionary](#offline-dictionary).
4. Signs the app: ad hoc by default, or with the hardened runtime if you set `PROMPTFLOAT_SIGN_IDENTITY`.

To run it like an installed app, drag `Build/Hover.app` to `/Applications`.

### Build a DMG

```sh
./build.sh          # same as ./build_dmg.sh
```

This builds the app and writes `outputs/Hover.dmg`, a compressed disk image with an `Applications` shortcut for drag-to-install. If `hdiutil create` can't use the disk-image device, for example in a sandboxed build environment, the script builds an HFS image with `hdiutil makehybrid` and converts it to the same format.

The default build is signed ad hoc, for local testing. To distribute to other Macs, sign with a Developer ID Application identity:

```sh
PROMPTFLOAT_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build_dmg.sh
```

For a public download that opens without warnings, you also need Apple notarization. Submit the DMG with `xcrun notarytool`, then staple the ticket with `xcrun stapler staple outputs/Hover.dmg`.

## Getting started

1. Launch Hover. It appears as an icon in the menu bar.
2. Open **Settings** (`⌘,`) from the menu bar icon or the gear in the composer.
3. Under **General → AI Model**, choose a provider and a model. Under **API Keys**, paste the key for that provider.
4. Optionally, choose response languages under **Response Languages**, and add or edit tabs under **Prompts**.
5. Press `⌃ ⌥ Space`, type or paste something, choose a tab and press `Return`.

Hover doesn't ask for Accessibility, Microphone, Screen Recording or Input Monitoring permission. Its global shortcuts use the Carbon hot-key API, which doesn't need them.

## Usage and shortcuts

| Shortcut | Scope | Action |
| --- | --- | --- |
| `⌃ ⌥ Space` | Global | Show or hide the Hover window |
| `⌃ N` | Global | Start a new conversation: clears messages, errors, attachments and the draft, and cancels the request in progress |
| `Return` | Composer | Send |
| `Shift + Return` | Composer | New line |
| `⌘ V` | Composer | Paste text, or attach the image on the clipboard |
| `⌘ ,` | App | Open Settings |
| `⌘ ⌥ 0` | App | Reset window size and position |
| Double-click window edge | Window | Reset to the default size |
| `⌘ Q` | App | Quit Hover |

The menu bar icon has **Show Hover**, **New Conversation**, **Reset Window Size & Position**, **Settings…** and **Quit Hover**.

Message actions in the chat:

- **Copy** a message.
- **Send it to another prompt tab**; its images go with it, and the target tab runs at once.

## Settings

Settings has three pages.

| Page | What you can change |
| --- | --- |
| **General** | Provider and model (click to pick, or scroll over the model button to step through them; models that accept images show a **Vision** badge), an API key per provider, **Sound & Haptics** (on/off, volume, theme), and a list of shortcuts |
| **Response Languages** | Which of the 15 languages appear as quick-switch codes in the composer; **Clear All** |
| **Prompts** | Add, reorder, rename, change the icon of, edit the instructions of, or delete tabs; **Reset Defaults** brings back Ask, Simplify, Polish and Summarize |

Preferences are stored in `UserDefaults` (domain `com.promptfloat.app`). API keys are stored separately, in the Keychain; see [Privacy](#privacy).

## Supported providers and models

| Provider | API endpoint | Models (default first) | Images |
| --- | --- | --- | --- |
| OpenAI | `https://api.openai.com/v1/responses` | GPT-5.6 Terra (default), GPT-5.6 Sol, GPT-5.6 Luna | All models |
| Claude (Anthropic) | `https://api.anthropic.com/v1/messages` | Claude Sonnet 5 (default), Claude Opus 5, Claude Haiku 4.5 | All models |
| Groq | `https://api.groq.com/openai/v1/chat/completions` | Qwen 3.6 27B (default), GPT-OSS 120B, GPT-OSS 20B | Qwen 3.6 27B only |
| Gemini (via Wetek) | `https://gemini.wetek.dev/v1beta/models/{model}:generateContent` | Gemini 2.5 Flash (default), Gemini 2.5 Pro, Gemini 3 Flash, Gemini 3.1 Pro | All models |

On Groq, choose **Qwen 3.6 27B** if you want to attach images; the GPT-OSS models accept text only.

The Gemini option sends requests to `gemini.wetek.dev`, a third-party endpoint, not to Google's API. Its key field expects a key in the `gp_…` format.

## Offline dictionary

The **Dictionary** tab is an offline **English ↔ Persian** dictionary that also gives English definitions:

- Type an English or Persian word. Results update as you type and also match close spellings.
- Each result shows the direction (`EN → FA`, `FA → EN`), pronunciation, part of speech, meanings, English definitions and example sentences, when the data has them.
- Click a related word in a result to look it up, then use the back button to return.
- **Recent Searches** keeps your recent lookups. You can remove them one at a time or clear them all.

The database (`Resources/dictionary.sqlite`) **isn't in the repository** because it is listed in `.gitignore`. Build it once before running `build_app.sh`:

```sh
python3 Scripts/build_dictionary.py
```

The script uses only the Python standard library. It downloads the source data into `work/dict_cache/` and writes `Resources/dictionary.sqlite`, an SQLite database with an FTS5 trigram index. Sources:

- [VahidN/EnglishToPersianDictionaries](https://github.com/VahidN/EnglishToPersianDictionaries) (Apache-2.0)
- [Vuizur/Wiktionary-Dictionaries](https://github.com/Vuizur/Wiktionary-Dictionaries), Persian–English (CC-BY-SA)
- [lostact/hayyim-dictionary](https://github.com/lostact/hayyim-dictionary) (public domain)
- [open-dict-data/ipa-dict](https://github.com/open-dict-data/ipa-dict) (MIT)
- [Open English WordNet](https://github.com/globalwordnet/english-wordnet) (2025 edition)
- [Tatoeba](https://tatoeba.org) sentence exports, for example sentences

Check each source's license before you redistribute a build that includes the database. If the database is missing, the app still runs, but dictionary lookups find nothing.

## Project structure

```text
Hover/
├── Package.swift                     # SwiftPM package "PromptFloat" (macOS 14, Swift 6 tools)
├── Sources/PromptFloat/
│   ├── AppDelegate.swift             # menu bar item, floating panel, global hot keys, settings window
│   ├── AppState.swift                # prompts, provider/model, languages, conversation, persistence
│   ├── AIClient.swift                # OpenAI / Anthropic / Groq / Gemini requests and response parsing
│   ├── KeychainStore.swift           # per-provider API keys in macOS Keychain
│   ├── Models.swift                  # prompt tabs, providers, models, response languages
│   ├── ComposerView.swift            # main composer + chat UI
│   ├── RichTextView.swift            # Markdown / RTL-aware rendering
│   ├── PromptTabControl.swift        # tab strip
│   ├── PromptQuickEditor.swift       # right-click in-place tab editor
│   ├── SettingsView.swift            # General / Response Languages / Prompts pages
│   ├── DictionaryEngine.swift        # SQLite lookup, fuzzy & lemma matching
│   ├── DictionaryResultsView.swift   # dictionary results and recent searches
│   ├── CuelumeEngine.swift           # live sound synthesis
│   ├── CuelumePalettes.swift         # sound themes
│   ├── TactileFeedback.swift         # haptics and motion curves
│   ├── ChoreographedControls.swift   # animated controls
│   ├── InteractionStyles.swift       # hover/press button styles
│   └── GlobalHotKey.swift            # Carbon RegisterEventHotKey wrapper
├── Tests/PromptFloatTests/           # XCTest: provider request/response handling, dictionary engine
├── Scripts/
│   ├── build_dictionary.py           # builds Resources/dictionary.sqlite
│   ├── make_icon.swift               # renders the 1024 px app icon
│   └── make_icns.swift               # converts the iconset to AppIcon.icns
├── Packaging/Info.plist
├── build_app.sh                      # universal .app build
├── build_dmg.sh                      # .app + DMG
├── build.sh                          # wrapper for build_dmg.sh
└── package.json                      # Cuelume reference palette (not needed to build the app)
```

## Tests

```sh
CLANG_MODULE_CACHE_PATH="$PWD/work/clang-module-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/work/swiftpm-module-cache" \
swift test --disable-sandbox
```

`ProviderClientTests` (in `OpenAIResponseTests.swift`) covers how requests are built and replies are parsed for the different providers. `DictionaryEngineTests` looks up real words, so build `Resources/dictionary.sqlite` first or those tests will fail.

## Troubleshooting

- **`⌃ ⌥ Space` or `⌃ N` does nothing.** Another app may have registered the same shortcut first. Quit the other app, or change its shortcut, and restart Hover.
- **`⌃ N` stops working in other apps.** Hover registers `⌃ N` as a global shortcut, so other apps don't receive it while Hover is running. This affects, for example, "next line" in Emacs-style text fields and terminals.
- **"There is no image on the clipboard."** The clipboard holds no image data that Hover can read. Copy the image again, or use the file picker.
- **The Groq image attachment is rejected.** Switch the model to **Qwen 3.6 27B**.
- **The Dictionary shows "No close dictionary match…" for every word.** `Resources/dictionary.sqlite` was missing when you built. Run `python3 Scripts/build_dictionary.py` and then `./build_app.sh` again.
- **macOS says the app can't be opened.** Ad-hoc builds from another Mac are blocked by Gatekeeper. Build it yourself, or sign and notarize it as described in [Build a DMG](#build-a-dmg).
- **The window is lost or the wrong size.** Use **Reset Window Size & Position** from the menu bar or press `⌘ ⌥ 0`.

## Privacy

- **There is no Hover server.** Prompts, conversation text and attached images go directly from your Mac to the provider you selected: `api.openai.com`, `api.anthropic.com`, `api.groq.com` or `gemini.wetek.dev`. That provider's terms and data policy apply. Hover has no telemetry or analytics.
- **API keys** are stored in the macOS Keychain as generic passwords (service `com.promptfloat.app.apikeys`, accessible after first unlock, on this device only). If an older version stored keys in a plaintext `~/Library/Application Support/PromptFloat/credentials.json` or in `UserDefaults`, they are moved into the Keychain and the plaintext copy is deleted.
- **Conversations are not saved to disk.** They exist only in memory and are gone when you start a new conversation or quit.
- **Saved locally in `UserDefaults`:** your prompt tabs, the selected tab, provider and model, response languages, recent dictionary searches and sound settings.
- **The dictionary runs fully offline** once the database is built.

## Uninstall

1. Quit Hover from the menu bar (**Quit Hover**).
2. Delete `Hover.app` from wherever you put it, for example `/Applications` or `Build/`.
3. Optionally, remove the settings and stored keys:

   ```sh
   defaults delete com.promptfloat.app
   ```

   To delete API keys, open **Keychain Access** and search for `com.promptfloat.app.apikeys`.

## About the name

The app is called **Hover**: that is the app bundle (`Hover.app`), its display name, its menus and the DMG. It started out as **PromptFloat**, and some internal names still use that: the Swift package and target (`PromptFloat`), the bundle ID (`com.promptfloat.app`), the signing variable (`PROMPTFLOAT_SIGN_IDENTITY`) and the Keychain service name. These are the same app.

## License

MIT. See [LICENSE](LICENSE).

The data in the optional dictionary database comes from the third-party sources listed under [Offline dictionary](#offline-dictionary), each under its own license.

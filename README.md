# MarketMind (Universal Capture Edition)

MarketMind is now a general-purpose local knowledge capture app for macOS.

It captures selected text/images from any app, stores source content immutably, indexes embeddings locally, and lets you retrieve relevant context on demand.

## Core Principles

- Immutable source: captured content is stored exactly as captured.
- Metadata, not mutation: local models generate tags/topic only, never rewrite source.
- Semantic retrieval: embeddings are used to find relevant captures quickly.
- Local-first: Ollama powers local generation/embedding models selected by the user.

## Main Features

- Global capture hotkey `Cmd+Shift+C` for current selection in any app.
- Auto-clipboard capture when you copy in supported AI contexts:
  - Browser tabs on `chatgpt.com`, `claude.ai`, `perplexity.ai`, `grok.com`, `genspark.com` / `genspark.ai`
  - Native Claude/Perplexity apps (heuristic app detection)
- Vault UI with search and drag-drop dropzone (PDF/images/text files).
- Clipboards tab for listening to captured knowledge (convert/play/open in Finder).
- Knowledge Box mode in Clipboards: multi-select clips, combine, and generate one consolidated audio file.
- Context Builder (`Cmd+Shift+Space`) for semantic retrieval and context block copy.
- User-selectable local Ollama models from installed model list.
- BYOK fields for OpenAI/Anthropic/Google provider keys (for optional remote synthesis flows).

## Requirements

- macOS 15+
- Xcode 16+
- Ollama running locally (`http://127.0.0.1:11434`)

## Setup

1. Install Ollama:

```bash
brew install ollama
ollama serve
```

2. Pull at least one generation model and one embedding-capable model:

```bash
ollama pull qwen2.5:7b-instruct-q4_K_M
ollama pull nomic-embed-text
```

3. Open `MarketMind.xcodeproj`, build, and run.

4. Grant Accessibility permissions (required for global capture hotkey simulation).

5. In app Settings:
- Refresh local model list.
- Select your generation and embedding models.
- Save model preferences.

## Hotkeys

- `Cmd+Shift+C`: Capture current selection.
- `Cmd+Shift+Space`: Open context builder.
- `Cmd+Shift+S`: Open context search.
- `Cmd+Shift+F`: Convert latest capture to audio.

## Data Storage

- Database: `~/Library/Application Support/MarketMind/marketmind.sqlite`
- Capture artifacts (images): `~/Library/Application Support/MarketMind/captures/`
- Clipboard audio: `~/Music/MarketMind Briefs/Clipboard Audio/`
- Knowledge-box audio: `~/Music/MarketMind Briefs/Clipboard Knowledge Boxes/`

## Migration Note

The app has been migrated away from market-specific scheduling and brittle browser-domain capture logic.
Legacy modules may still exist in source but are no longer the primary workflow.

## Architecture

```text
MarketMind.app
├── Clipboard/      # universal capture service
├── Core/           # coordinator + database + settings
├── LLM/            # Ollama client (generation + embeddings)
├── Models/         # Capture and related data models
├── Views/          # Vault, Context Builder, Settings, Dashboard
└── Hotkeys/        # global shortcut registration
```

# Complete Usage Recipe (Universal Capture)

This is the practical setup and daily operating flow for the new general-purpose MarketMind architecture.

## 1) One-Time Setup

### 1.1 Install Ollama and models

```bash
brew install ollama
ollama serve
ollama pull qwen2.5:7b-instruct-q4_K_M
ollama pull nomic-embed-text
```

Optional: pull additional local models you want to choose in Settings.

```bash
ollama list
```

### 1.2 Build and run

1. Open `MarketMind.xcodeproj`.
2. Build and run.
3. Grant Accessibility permissions (required for universal capture hotkey).

### 1.3 Configure models

In `Settings` tab:

1. Click `Refresh Models`.
2. Select:
- Generation model
- Embedding model
3. Click `Apply Models`.

## 2) Daily Workflow

### Capture

1. Copy in supported AI apps/sites to auto-capture:
- `chatgpt.com`
- `claude.ai`
- `perplexity.ai`
- `grok.com`
- `genspark.com` / `genspark.ai`
2. Native Claude and Perplexity apps are also auto-detected.
3. For any other app/context, highlight text and press `Cmd+Shift+C`.
4. Confirm capture appears in `Vault`.
5. Open `Clipboards` tab to convert captures to audio and listen locally.

### Dropzone

1. Open `Vault`.
2. Drag and drop PDFs/images/text files into the dropzone.
3. Confirm they are added to vault entries.

### Semantic retrieval

1. Open `Context` tab (or `Cmd+Shift+Space`).
2. Enter a query.
3. Click `Search`.
4. Click `Copy Context Block` to paste into your LLM/document.

### Listen to knowledge (TTS)

1. Open `Clipboards`.
2. Select an entry and click `Convert to Audio`.
3. Use `Play` for in-app playback or `Open in Finder` for the source file.
4. Optional hotkey: `Cmd+Shift+F` converts the latest capture to audio.
5. Chatterbox is used as primary TTS engine; macOS voice is fallback only when needed.

### Knowledge Box (combine multiple clipboards)

1. Open `Clipboards`.
2. Select multiple captured clips using the circle/check selector.
3. Click `Create Consolidated Audio`.
4. MarketMind creates one combined Knowledge Box capture and one consolidated audio file.

## 3) Immutable-Source Behavior

- Captured source content is stored exactly as captured.
- Local model post-processing is metadata-only (topic/tags JSON).
- Semantic search operates on embeddings from original source text.
- Context copy uses original captured content, not rewritten summaries.

## 4) BYOK Settings

Use `Settings -> BYOK Synthesis` to save provider keys:

- OpenAI
- Anthropic
- Google

These keys are optional and intended for heavy remote synthesis workflows.

## 5) Storage Paths

- SQLite database: `~/Library/Application Support/MarketMind/marketmind.sqlite`
- Capture image artifacts: `~/Library/Application Support/MarketMind/captures/images/`
- Clipboard audio folder: `~/Music/MarketMind Briefs/Clipboard Audio/`
- Knowledge-box audio folder: `~/Music/MarketMind Briefs/Clipboard Knowledge Boxes/`

## 6) Troubleshooting

### Capture hotkey does nothing

- Verify Accessibility permission is granted for the app.
- Ensure text is actually selected in the front app before pressing `Cmd+Shift+C`.

### Semantic search returns no strong matches

- Ensure Ollama is running.
- Ensure embedding model is installed and selected in Settings.
- Check that captures exist in Vault.

### No local models appear in Settings

```bash
ollama serve
ollama list
```

Then click `Refresh Models` in app settings.

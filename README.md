# AikiTab ✨

**AI autocomplete for Mac.  Type anywhere, let local AI finish your thoughts, and press Tab to accept. Free and private.**

No subscriptions. No API keys.

![macOS 13+](https://img.shields.io/badge/macOS-13%2B-24292f) ![Swift](https://img.shields.io/badge/Swift-5.9%2B-f05138) [![FSL-1.1-MIT](https://img.shields.io/badge/license-FSL--1.1--MIT-16835b)](LICENSE)

<a href="https://www.youtube.com/shorts/BlMFkjOZJ2w"><img src="media/AikiTab-Cover.jpg" width="230" alt="Watch AikiTab autocomplete beyond VS Code on YouTube"></a>

[Watch the 18-second demo on YouTube](https://www.youtube.com/shorts/BlMFkjOZJ2w)

## Installation

1. [Download the installer ZIP](https://github.com/anielhub-guru/AikiTab/releases/latest/download/Install-AikiTab.zip) and unzip it. Or [build from source](#build-from-source).
2. Open **Install AikiTab.app**. Setup reuses Ollama and Qwen2.5-Coder 0.5B Base if available, or downloads what's missing. The model is about 531 MB.
3. Enable **AikiTab** in **System Settings → Privacy & Security → Accessibility**. Look for AikiTab in your menu bar.

AikiTab runs on Intel and Apple silicon Macs with macOS 13 or later. Check [Ollama’s requirements](https://docs.ollama.com/macos) too. The installer is locally signed and hasn’t been notarized by Apple, so macOS may block it.

## Give it a spin

Open TextEdit, type `The capital of France is`, add a space and pause. Grey text appears at the cursor when a suggestion is available.

**Tab** accepts · **Esc** dismisses · **Keep typing** to go your own way

Writing code? Try this in a blank document and pause after the final `return` and a space.

```python
def average(numbers):
    if not numbers:
        return 0
    return
```

Suggestions can span up to five lines. Try Notes, Pages, TextEdit, or Gmail and ChatGPT in Chrome. Support depends on how each editor exposes text and cursor position to macOS.

Click **AikiTab → Autocomplete** to toggle suggestions. Pick an installed Ollama model under **AikiTab → Model**. AikiTab remembers your choice. Qwen2.5-Coder 0.5B Base is the default. Larger models can take longer, and general-purpose models may produce less useful completions.

Chrome support includes normal web forms, rich-text fields and Ace editors such as JSON Formatter. Ace previews use the current line. Custom editors must expose text and a usable caret to macOS.

| Menu bar | Meaning |
| --- | --- |
| `AikiTab` | Ready |
| `AikiTab ~` | No eligible cursor. Try the end of a line. |
| `AikiTab !` | Check Accessibility, Ollama or the model |
| `AikiTab ○` | Autocomplete is off |

## Privacy

AikiTab watches for keystrokes and sends nearby text to Ollama on your Mac (`127.0.0.1`). It skips marked password fields, stores no typed text and leaves your clipboard alone. Switch it off before typing sensitive information into ordinary fields.

## Build from source

With Xcode Command Line Tools installed, run these commands from the project folder.

```sh
bash package.sh
open "Install AikiTab.app"
```

The first command builds the app, installer and release ZIP. The second starts setup. You may need to grant Accessibility again after rebuilding.

## Support

☕ If AikiTab saves you a few keystrokes, [buy me a coffee](https://selar.com/showlove/oluwaseundaniel).

## License

AikiTab is available under the [Functional Source License 1.1 with MIT Future License](LICENSE) (FSL-1.1-MIT). You can use it internally, study it, modify it and share it under the license terms. The license restricts offering the software to others in a competing commercial product or service.

Each version also becomes available under MIT two years after its release. Ollama and Qwen have their own licenses.

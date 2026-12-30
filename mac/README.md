# Sulekhanee Native Keyboard for macOS

Thirteen Indian languages with smart vowel/matra switching, automatic Sanskrit avagraha (`ऽ`), and customizable **My Keys** layouts:

Sanskrit · Kannada · Hindi · Marathi · Konkani · Telugu · Tamil · Malayalam · Punjabi · Gujarati · Bengali · Assamese · Odia

## Credits
- **macOS version:** Dr. Gopalakrishna Hangari, made with the Windows version as the reference
- **Sulekhanee and its Windows version (main author):** Dr. Narayan Raikar

## Easy Install (Single-Click)

1. Download **`Sulekhanee-3.8.5-macOS.pkg`** (or `.dmg`) from **GitHub Releases**.
2. Double-click the `.pkg` file and follow the installer.
   - If macOS Gatekeeper says it cannot be verified: **Control-click (Right-click)** the `.pkg` → **Open** → **Open** (or go to **System Settings → Privacy & Security → Open Anyway**).
3. Open **System Settings → Keyboard → Input Sources → Edit… → `+`**, search **Sulekhanee**, and add your languages.
4. Switch keyboards from the **Input menu** in the menu bar (or **Control+Space** / **Globe** key).

## Sulekhanee Editor

The installer also puts **Sulekhanee Editor** in Applications: a text editor that types all thirteen languages by itself, converts old-font text (Nudi, Baraha, Kruti Dev, Bamini, Bijoy) to Unicode and exports to Word. `Option+1` to `Option+0` choose a language and `Command+Shift+Space` switches between English and your language. Its [help page](docs/EDITOR_MAC.html) lists every shortcut; in the editor it is Help → Sulekhanee Editor Help.

## One-Line Terminal Install (from GitHub)

```bash
curl -fsSL https://raw.githubusercontent.com/hangaritech/Sulekhanee/main/mac/quick_install.sh | bash
```

## Build from Source

Requires Xcode Command Line Tools (`xcode-select --install`) and Python 3:

```bash
./mac/build.sh      # builds universal arm64 + x86_64 Sulekhanee.app and Sulekhanee Editor.app, and runs the tests
./mac/package.sh    # builds .pkg and .dmg in build/mac/
./mac/install.sh    # installs directly to ~/Library/Input Methods/ and ~/Applications/
```

Without a Mac, `./mac/tests/gnustep/run.sh` tests the same code on Linux with GNUstep.

## Keyboard Layout Charts

Visual Mac keyboard layout PNGs for all 13 languages are in [`mac/docs/layouts/`](docs/layouts/).

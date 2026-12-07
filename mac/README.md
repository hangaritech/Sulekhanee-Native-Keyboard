# Sulekhanee Native Keyboard for macOS

Thirteen Indian languages with smart vowel/matra switching, automatic Sanskrit avagraha (`ऽ`), and customizable **My Keys** layouts:

Sanskrit · Kannada · Hindi · Marathi · Konkani · Telugu · Tamil · Malayalam · Punjabi · Gujarati · Bengali · Assamese · Odia

## Credits
- **Developer (Windows, main author):** Dr. Narayan Raikar
- **Converted to Mac by:** Dr. Gopalakrishna Hangari

## Easy Install (Single-Click)

1. Download **`Sulekhanee-3.5.3-macOS.pkg`** (or `.dmg`) from **GitHub Releases**.
2. Double-click the `.pkg` file and follow the installer.
   - If macOS Gatekeeper says it cannot be verified: **Control-click (Right-click)** the `.pkg` → **Open** → **Open** (or go to **System Settings → Privacy & Security → Open Anyway**).
3. Open **System Settings → Keyboard → Input Sources → Edit… → `+`**, search **Sulekhanee**, and add your languages.
4. Switch keyboards from the **Input menu** in the menu bar (or **Control+Space** / **Globe** key).

## One-Line Terminal Install (from GitHub)

```bash
curl -fsSL https://raw.githubusercontent.com/hangaritech/Sulekhanee/main/mac/quick_install.sh | bash
```

## Build from Source

Requires Xcode Command Line Tools (`xcode-select --install`) and Python 3:

```bash
./mac/build.sh      # builds universal arm64 + x86_64 Sulekhanee.app
./mac/package.sh    # builds .pkg and .dmg in build/mac/
./mac/install.sh    # installs directly to ~/Library/Input Methods/
```

## Keyboard Layout Charts

Visual Mac keyboard layout PNGs for all 13 languages are in [`mac/docs/layouts/`](docs/layouts/).

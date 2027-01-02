# 🚀 AbabilX Talk (AbabilX Desktop)

> The AbabilX desktop app: end-to-end encrypted chat, voice and video calls, channels, Spaces and team boards.

[![Release](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fassetsbox.ababilx.com%2Fdesktop%2Frelease.json&query=%24.version&prefix=v&label=Latest%20Version&color=blue)](https://assetsbox.ababilx.com/desktop/release.json)
[![Platforms](https://img.shields.io/badge/Platforms-macOS%20%7C%20Windows%20%7C%20Linux-brightgreen)](#quick-install)
[![License](https://img.shields.io/badge/License-Proprietary-orange)](#)

---

## ⚡ Quick One-Line Install (Terminal / Shell)

Install or update AbabilX Talk directly from your terminal with a single command:

### 🍎 macOS & 🐧 Linux
```bash
curl -fsSL https://raw.githubusercontent.com/AbabilX/ababilxdesktop/main/install.sh | bash
```
*Auto-detects macOS (Apple Silicon M1 or newer; no Intel build yet) and Linux (x86_64; no arm64 build yet), installs the app, removes Gatekeeper quarantine flags, and registers system URL deep links.*

Add `ABABILX_DRY_RUN=1` before `bash` to try it without installing anything: it downloads the newest file, checks it, prints its address and deletes it again.

### 🪟 Windows (PowerShell)
```powershell
irm https://raw.githubusercontent.com/AbabilX/ababilxdesktop/main/install.ps1 | iex
```
*Downloads the installer, checks it, installs the app without a setup wizard or an administrator prompt, and opens it.*

Run `$env:ABABILX_DRY_RUN = "1"` first to try it without installing anything.

### 🔒 What the installers check

- They read the newest version from [`release.json`](https://assetsbox.ababilx.com/desktop/release.json) and accept only files from that same server.
- They compare the download with the `sha256` in `release.json` **before** they touch the installed app. A file that does not match is refused.
- A release published without a `sha256` still installs, with a warning that the file was not checked.
- If `release.json` cannot be read, or it has no file for your system, they stop and change nothing. They never install an older version instead. Try again later.

### 🔄 Update an existing install

Run the **same command again**. It downloads the newest release, quits the running app,
replaces `/Applications/AbabilX Talk.app` (macOS; an old `Ababil Talk.app` or `AbabilX.app` is removed) and reopens it. Nothing else to uninstall first.
On Windows the new version goes over the old one, so your sign-in, messages, "open at login" and taskbar pin stay.

Verify the installed version afterwards:

```bash
# macOS
defaults read "/Applications/AbabilX Talk.app/Contents/Info" CFBundleShortVersionString
```

---

## 📦 Direct Downloads

[`release.json`](https://assetsbox.ababilx.com/desktop/release.json) lists the newest version, with the
download link (`url`) of each file and, for releases after 0.2.18, its `sha256`:

| **Platform** | Architecture | File |
| :--- | :--- | :--- |
| **macOS** | Apple Silicon (`arm64`) | `AbabilX_aarch64.dmg` |
| **Windows** | 64-bit (`x64`) | `AbabilX_setup.exe` |
| **Linux** | 64-bit (`x86_64`) | `AbabilX_amd64.AppImage` or `AbabilX_amd64.deb`, when the release includes them |

The one-line installers above are easier: they find the right file and check it for you.
The [GitHub releases](https://github.com/AbabilX/ababilxdesktop/releases) of this repository are old and no longer updated.

---

## 🛠️ Manual Installation & Security Permissions

### macOS (Gatekeeper Bypass)
If macOS shows *"AbabilX Talk cannot be opened because Apple cannot check it for malicious software"*:
1. Run this command in Terminal to un-quarantine the application:
   ```bash
   xattr -cr "/Applications/AbabilX Talk.app"
   # older builds were named "Ababil Talk.app" or "AbabilX.app"
   ```
2. Or open **System Settings → Privacy & Security → Click "Open Anyway"**.

### Windows (SmartScreen Bypass)
If Windows SmartScreen prompts on first launch:
1. Click **More info**.
2. Click **Run anyway**.

### Linux (AppImage Permissions)
```bash
chmod +x AbabilX_amd64.AppImage
./AbabilX_amd64.AppImage
```

---

## 🔄 Updates

AbabilX Talk checks for a newer version on startup and every 6 hours. When one exists, a dialog
shows the install command for your OS:

| Platform | Command |
| :--- | :--- |
| macOS / Linux | `curl -fsSL https://raw.githubusercontent.com/AbabilX/ababilxdesktop/main/install.sh \| bash` |
| Windows | `irm https://raw.githubusercontent.com/AbabilX/ababilxdesktop/main/install.ps1 \| iex` |

Press **Copy command & quit**: the app copies the command and closes itself (closing the
window alone only hides it to the tray, and the installer cannot replace a running app).
Paste the command into a terminal; the installer downloads the newest release, replaces the
app, and reopens it.

The app does **not** replace itself in the background. Updating is always a deliberate,
user-run step.

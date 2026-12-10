# Running `moat` on Windows (WSL2)

This guide sets up the Aalto `moat` AI-agent sandbox on Windows 11 using **Windows Subsystem for Linux (WSL2)** so you can run sandboxed terminal agents, VS Code, or VSCodium directly on your Windows desktop.

## Prerequisites

- **Windows 11** (recommended for mirrored networking and WSLg GUI support).
- **Aalto network** (on campus or connected via **Aalto VPN**) during installation so `moat-harness-conf` can configure the Aalto LLM Gateway.

---

## Step 1: Configure WSL2

Open **PowerShell** (press `Win`, type `PowerShell`, and open it) and run:

```powershell
Set-Content -Path "$env:USERPROFILE\.wslconfig" -Value "[wsl2]`nnetworkingMode=mirrored`ndnsTunneling=true`nautoProxy=true" -Encoding Ascii
Set-Content -Path "$env:USERPROFILE\.wslgconfig" -Value "[system-distro-env]`nWESTON_RDP_HI_DPI_SCALING=false" -Encoding Ascii
```

> **Note:** This overwrites any existing `.wslconfig` or `.wslgconfig`. If you already have custom WSL settings, edit those files manually instead.

**Alternative route:** Download [`.wslconfig`](.wslconfig) and [`.wslgconfig`](.wslgconfig), press `Win + R`, type `%USERPROFILE%` to open your Windows user folder, and place both files there (keeping the leading dot and no `.txt` extension).

---

## Step 2: Install WSL2 and Ubuntu

In the same **PowerShell** window, run to install Linux (at the end of the installation, you will be prompted to create a username and a password):

```powershell
wsl --install -d Ubuntu
```

Restart Windows if prompted, then open **Ubuntu** from the Start menu.

---

## Step 3: Install `moat` (Ubuntu Terminal)

If Ubuntu is not already open, start it from the Start menu (or run `wsl` in PowerShell). Inside the Ubuntu terminal, run:

```bash
cd ~
curl -O -sSL https://raw.githubusercontent.com/AaltoRSE/aalto-moat/refs/heads/main/aalto-ubuntu/install_moat.sh
bash install_moat.sh && source ~/.bashrc
```

During setup, you will be prompted for your Aalto LLM Gateway API key:
1. Open [https://llm-gateway.aalto.fi/](https://llm-gateway.aalto.fi/) and log in.
2. Go to the **Keys** tab, click **Add Key**, and click the **Copy** button.
3. Paste the key when asked into the terminal (right-click or `Ctrl+Shift+V`) and press `Enter`. Nothing will appear on screen while pasting—this is normal.

---

## Step 4: Quick Start

Always `cd` into a **specific project folder** before launching `moat`—never run it from your Windows user root (`C:\Users\<username>`), or the sandbox will mount your entire Windows profile.

- **From Windows (PowerShell / Command Prompt inside a project folder):**
  ```powershell
  wsl bash -ic "moat run -n vscode"
  ```
- **From Ubuntu (recommended for large repos, `git`, and faster builds):**
  ```bash
  mkdir -p ~/agent-projects/my-project && cd ~/agent-projects/my-project
  moat run -n agents   # or: moat run -n vscode
  ```
  *(Inside VS Code's integrated terminal you are already inside the sandbox—run `opencode` directly, not `moat run`.)*

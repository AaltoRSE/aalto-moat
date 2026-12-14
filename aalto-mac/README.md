# moat installer (macOS / Aalto Ubuntu)

`install_moat.sh` installs the [moat](https://github.com/AaltoRSE/moat) sandbox tool user-locally — no root required (sudo is only used as a fallback when installing system packages).

## What gets installed where

| Path | What |
|------|------|
| `~/.local/bin/moat` | moat binary (latest [AaltoRSE/moat](https://github.com/AaltoRSE/moat) release) |
| `~/.local/bin/moat-harness-conf` | harness configuration tool (latest [AaltoRSE/moat-harness-conf](https://github.com/AaltoRSE/moat-harness-conf) release) |
| `~/.config/moat/moat-config.yaml` | default sandbox configuration (an existing config is **never** overwritten) |
| `~/.config/moat-install/providers.json` | LLM provider specification (refreshed on every run) |
| `~/agents-home` | agent home directories (created by `moat-harness-conf`) |

On Linux, missing system packages (`curl`, `tar`, `apptainer`) are installed via `aptdcon`, falling back to `sudo apt-get install`.

On macOS, nothing is installed: `curl` and `tar` ship with the system, and [Docker](https://www.docker.com/products/docker-desktop/) (the only container runtime moat supports on macOS) is only checked for — if it is missing or not running, the script prints instructions instead.

All paths and download URLs are defined as variables at the top of the script.

## Usage

```bash
curl -O -sSL https://raw.githubusercontent.com/AaltoRSE/aalto-moat/refs/heads/main/scripts/install_moat.sh
bash install_moat.sh
```

or from a checkout:

```bash
./install_moat.sh [install|uninstall] [-h|--help]
```

## Notes

- **Aalto network**: LLM provider setup only runs on the Aalto network. The script asks for confirmation and verifies connectivity; if the check fails, provider setup is skipped and can be done later by re-running the script.
- **macOS**: moat requires [Docker Desktop](https://www.docker.com/products/docker-desktop/) (the only runtime it supports on macOS). The installer checks for Docker and warns with install instructions if it is missing or its daemon is not running; it does not install Docker itself.
- **Re-running is safe**: binaries are upgraded to the latest release, your `moat-config.yaml` is preserved.
- **Uninstall**: removes each installed file individually (no recursive deletion) and leaves `~/agents-home` and system packages untouched.
- Prompts read from the terminal, so the script also works when piped to bash.

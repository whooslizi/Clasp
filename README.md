# Clasp

A PIN lock screen for KOReader on a jailbroken Kindle.

> **Warning:** Clasp was written with the help of AI agents (Claude). See [CLAUDE.md](CLAUDE.md) for the developer and agent notes. If you would rather not use software co-written with AI, please don't install it.

## Features

- Locks when the sleep cover closes, when the power button is pressed, or after an idle timeout
- Lockgate: optionally unlock when your PIN appears anywhere inside a longer string of digits
- Manual or Auto confirm: press the check button, or unlock as soon as the right digits are in
- The PIN is stored salted and hashed (SHA-256), never in plain text
- Asks for a PIN on first run; Check for update from the menu

Clasp only locks KOReader, not the Kindle itself. It is a casual privacy lock, not a security boundary.

## Install

1. Download `clasp.koplugin-v<version>.zip` from the latest release, or clone this repo.
2. Copy the `clasp.koplugin` folder into `koreader/plugins/` on the Kindle.
3. Restart KOReader.
4. Choose a PIN when Clasp asks. Settings are under Tools > More tools > Clasp.

## More

- [docs.md](docs.md): user guide (setup, Lockgate, forgot PIN, FAQ)
- [CLAUDE.md](CLAUDE.md): developer notes

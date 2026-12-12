# whittle-apps

Small apps and widgets built on [Whittle](https://github.com/filipecabaco/whittle), the harness for small local models on your Mac, starting with a Raycast extension. Whittle stays the harness; the apps here only talk to it through its public interfaces: the `whittle` command with `--json` output, ACP (`whittle acp`), MCP (`whittle mcp`) and `whittle serve`. None of them reach into Whittle's internals.

Website: https://filipecabaco.github.io/whittle-apps/

## Install

On a Mac with Apple silicon and [Raycast](https://www.raycast.com):

```sh
curl -fsSL https://filipecabaco.github.io/whittle-apps/install.sh | sh
```

The [script](site/install.sh) checks that Raycast is there and that Whittle answers. If Whittle isn't installed, it offers to run [Whittle's installer](https://filipecabaco.github.io/whittle/#install) first; then run `whittle setup` for the models. It downloads the latest release of the extension, checks its SHA-256, puts it in `~/.local/share/whittle-apps/raycast`, and has Raycast import it. Raycast asks first. For the widgets, then run Manage Widgets in Raycast. If nothing opens, run Import Extension in Raycast and choose that folder. Raycast keeps its own copy, so run the installer again to update. `WHITTLE_APPS_VERSION=v0.1.N` picks a release.

## Raycast

`raycast/` is a Raycast extension: Ask Whittle, Run a Command, Missed Requests, Make a Widget and Clean Clipboard, a widget of recent answers, and four widgets you fill with Make a Widget (or `whittle widget "battery and disk"`). It answers faster while `whittle serve` is running.

It's plain JavaScript that Raycast runs as it is, so it needs no Node, npm or compile step. To work on it, install it from a clone instead:

```sh
elixir install.exs
```

That checks the extension, checks that Whittle answers, then has Raycast import `raycast/` from the clone through its import-extension link. Run it again after changing anything. `elixir install.exs --dry-run` does the checks and prints the link without opening Raycast.

To check the extension alone (every command and widget has its file, each file parses with `node --check` if Node is installed, and nothing talks to anything but Whittle):

```sh
elixir scripts/check-raycast.exs
```

### What it uses from Whittle

`whittle run --json` (with `--model`, `--file`, `--command`, and `--yes` once someone agrees; a chain of models answers with `status` and `answer`, or asks with `step` and `shown`), `list --json`, `clean --json` (text on stdin), `retro --json`, `retro teach`, `retro forget`, `retro new`, and `widget --json --slot N`, `widget slots`, `widget draw N`, `widget clear N`. Whittle's README documents these as stable for apps.

## The website

`site/` builds into `docs/` with `elixir site/build.exs`; the commands and widgets it lists are read from `raycast/package.json`. It shares Whittle's design (Whittle's `DESIGN.md`). CI (`.github/workflows/ci.yml`) checks the extension and builds the site on every push. On `main` it packs `raycast/` as `whittle-raycast.tar.gz` with its SHA-256, releases it as `v0.1.N` (N is the run number), then publishes the site, with `install.sh`, to GitHub Pages. Pages must be set to deploy from GitHub Actions in the repository's settings.

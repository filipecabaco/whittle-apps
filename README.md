# whittle-apps

Small apps and widgets built on [Whittle](https://github.com/filipecabaco/whittle), the harness for small local models on your Mac, starting with a Raycast extension. Whittle stays the harness; the apps here only talk to it through its public interfaces: the `whittle` command with `--json` output, ACP (`whittle acp`), MCP (`whittle mcp`) and `whittle serve`. None of them reach into Whittle's internals.

Website: https://filipecabaco.github.io/whittle-apps/

## Install

On a Mac with Apple silicon and [Raycast](https://www.raycast.com):

```sh
curl -fsSL https://filipecabaco.github.io/whittle-apps/install.sh | sh
```

The [script](site/install.sh) checks that Raycast is there and that Whittle answers. If Whittle isn't installed, it offers to run [Whittle's installer](https://filipecabaco.github.io/whittle/#install) first; then run `whittle setup` for the models. It downloads the latest release, checks each file's SHA-256, puts `whittle-micro` next to `whittle`, the extension in `~/.local/share/whittle-apps/raycast`, and has Raycast import it. Raycast asks first. For the widgets, then run Manage Widgets in Raycast. If nothing opens, run Import Extension in Raycast and choose that folder. Raycast keeps its own copy, so run the installer again to update. `WHITTLE_APPS_VERSION=v0.1.N` picks a release.

## Micro apps

`micro/` is `whittle-micro`, which makes micro apps: small pages that each ask one of Whittle's models on this Mac.

```sh
whittle-micro make "my docker containers"     # Made docker-containers, a board that runs every 30 seconds, asking docker.
whittle-micro open docker-containers          # serves it at http://127.0.0.1:4749 and opens it
whittle-micro list
```

Making one writes no code. Whittle picks the model, with `whittle run --why --json`, as it would for any request; with none for it, nothing is made, and it says to teach or start a model with `whittle retro`. The model's kind picks one of three tested blocks, which `--as` overrides:

- `board`, for a model that runs commands (`cli`): runs the request it was made from, and again every 30 seconds (`--every`).
- `ask`, for a model that answers (`text`, `writer`, `chain`): what you type goes to it.
- `paste`, for a model that reads text (`tool`, such as `leak-guard` or `jq`): the text goes to Whittle as a file in a folder of its own, removed afterwards.

An app is one JSON file in `~/.local/share/whittle-apps/micro`. When a command would change something, the page shows what would run, and runs it with `--yes` only once you agree. The server listens on 127.0.0.1 only, answers only a Host of 127.0.0.1 or localhost on its port, turns away other sites' Origin, and runs nothing without a key it makes each time it starts, which only its own pages carry. It stops after an hour unused (`whittle-micro serve --idle MINUTES`).

It's a Mix project packed by [Ampoule](https://github.com/filipecabaco/ampoule) into one file, so nobody needs Elixir to run it. Its sandbox (`micro/ampoule.toml`) lets it start only `whittle` and `open`, listen only on 4749, and see only `~/.local/share/whittle-apps` and `~/.whittle`. To work on it: `cd micro && mix test`, and `MIX_ENV=prod ampoule release` to pack it.

## Raycast

`raycast/` is a Raycast extension: Ask Whittle, Run a Command, Missed Requests, Make a Widget, Clean Clipboard and Micro Apps, a widget of recent answers, and four widgets you fill with Make a Widget (or `whittle widget "battery and disk"`). It answers faster while `whittle serve` is running.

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

`whittle-micro` uses `run --json` (with `--model`, `--file`, `--command`, `--target`, `--repo`, `--count` and `--yes`), `list --json`, and `run --why --json`, `{model, why, needs}`, to decide which model an app asks. Whittle's README doesn't list `--why --json` as stable yet.

## The website

`site/` builds into `docs/` with `elixir site/build.exs`; the commands and widgets it lists are read from `raycast/package.json`. It shares Whittle's design (Whittle's `DESIGN.md`). CI (`.github/workflows/ci.yml`) checks the extension, tests `whittle-micro` and builds the site on every push. On `main` it packs `raycast/` as `whittle-raycast.tar.gz` and `micro/` with Ampoule as `whittle-micro-aarch64-darwin`, each with its SHA-256, releases them as `v0.1.N` (N is the run number), then publishes the site, with `install.sh`, to GitHub Pages. Pages must be set to deploy from GitHub Actions in the repository's settings.

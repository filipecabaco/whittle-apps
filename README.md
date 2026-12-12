# whittle-apps

Small apps and widgets built on [Whittle](https://github.com/filipecabaco/whittle), the harness for small local models on your Mac, behind one command, `whittle-apps`: micro apps, and a Raycast extension. Whittle stays the harness; the apps here only talk to it through its public interfaces: the `whittle` command with `--json` output, ACP (`whittle acp`), MCP (`whittle mcp`) and `whittle serve`. None of them reach into Whittle's internals.

Website: https://filipecabaco.github.io/whittle-apps/

## Install

On a Mac with Apple silicon and [Raycast](https://www.raycast.com):

```sh
curl -fsSL https://filipecabaco.github.io/whittle-apps/install.sh | sh
```

The [script](site/install.sh) checks that Raycast is there and that Whittle answers. If Whittle isn't installed, it offers to run [Whittle's installer](https://filipecabaco.github.io/whittle/#install) first; then run `whittle setup` for the models. It downloads the latest release, checks each file's SHA-256, puts the `whittle-apps` command next to `whittle`, the extension in `~/.local/share/whittle-apps/raycast`, and has Raycast import it. Raycast asks first. For the widgets, then run Manage Widgets in Raycast. If nothing opens, run Import Extension in Raycast and choose that folder. Raycast keeps its own copy, so run the installer again to update everything. `WHITTLE_APPS_VERSION=v0.1.N` picks a release.

## One command

Everything here is behind `whittle-apps`:

```sh
whittle-apps status      # what's installed: Whittle, the Raycast extension, micro apps
whittle-apps raycast     # have Raycast import the extension again (Raycast asks first)
whittle-apps micro ...   # micro apps, below
whittle-apps help
```

`whittle-apps` keeps everything in `~/.local/share/whittle-apps` (`WHITTLE_APPS_HOME`): the extension in `raycast`, micro apps in `micro`. Micro apps were a command of their own, `whittle-micro`, before v0.1.6. The installer turns an old `whittle-micro` into a shim for `whittle-apps micro`, so it keeps working.

## Micro apps

`whittle-apps micro` makes micro apps: small pages that each ask one of Whittle's models on this Mac.

```sh
whittle-apps micro make "which docker containers are running" --name containers
# Made containers, a board that runs every 30 seconds, asking docker.
# Its page shows a count and a table, with Names, Status.
whittle-apps micro open containers                 # serves it at http://127.0.0.1:4749 and opens it
whittle-apps micro list
```

Making one writes no code. Whittle picks the model, with `whittle run --why --json`, as it would for any request. The model's kind picks one of three tested blocks, which `--as` overrides:

- `board`, for a model that runs commands (`cli`): runs the request it was made from, and again every 30 seconds (`--every`).
- `ask`, for a model that answers (`text`, `writer`, `chain`): what you type goes to it.
- `paste`, for a model that reads text (`tool`, such as `leak-guard` or `jq`): the text goes to Whittle as a file in a folder of its own, removed afterwards.

A board's page is designed from its first answer. While it's made, whittle-apps asks the model once, as the page would, without `--yes`, so nothing changes. It reads the answer's shape and composes the components below, writing no code and asking no other model:

- Readings, where Whittle gives each row just a `Name` and a `Value` (battery, the time in Tokyo and Lisbon, what's using the processor): a stat for each.
- A list (containers, pods): a count, then a table whose columns are the fields Whittle chose to show, named as the command named them (`Names`, `Ready`, `Status`), the state as a badge.
- No rows, an error, or a question: the block's own look.

The page fills the same design with every new answer. `whittle-apps micro design NAME` designs it again from what the model answers now, and `--plain` keeps the block's look.

### Large models

Whittle sorts a request by comparing it with short ones each model takes, such as "my linear issues", so a long description of an app finds no small model. Then whittle-apps asks Whittle's large model (the one `whittle large` lists as the default), through `whittle acp`:

```sh
whittle-apps micro make "Linear counter with all the tasks assigned to me and their state if they are not done, cancelled, duplicated, etc" --name linear-tracker
# Made linear-tracker, a board that runs every 30 seconds, asking linear with "my linear issues", as the large model put it.
```

- The large model reads the description and Whittle's small models, each with a request it takes, and says which model and what short request to send it. That request is run on that model once, and kept only if the model takes it. If the model turns it down, what it said (often the commands it has) goes back to the large model once.
- A model that takes it but can't run yet, such as Linear before `whittle connect linear`, is kept, and `make` says what to do. Then `whittle-apps micro design NAME` designs its page from real data.
- When no small model can do it, the app asks the large model itself: what you type, or paste, goes to it after the app's own words. `--model large` builds on the large model without asking which.

The large model only gets words: whittle-apps offers it no files, no terminal and no tools, in a session with an empty folder. Each call starts `whittle acp` and stops it when it's answered, so nothing is left running. It needs a large model added with `whittle large add`; without one, `make` says so. Whittle starts its engine when it's wanted, so the first answer can take a while.

### Components and themes

Each block's page is a tree of components, like [shadcn/ui](https://ui.shadcn.com)'s: `stack`, `grid`, `card`, `separator`, `tabs`, `heading`, `text`, `badge`, `alert`, `code`, `kbd`, `stat`, `progress`, `table`, `list`, `fields`, `empty`, `skeleton`, `input`, `textarea`, `select`, `button`, `result`, `updated` and `theme`. A tree is JSON: `{"type": "card", "props": {"title": "Containers"}, "children": [...]}`. Props can read the model's answer with `{{result.view.rows.length}}`, an `each` repeats a part for every row, and an `if` shows it only when a value is there.

```sh
whittle-apps micro components                          # every component, its props and an example
whittle-apps micro view containers > tree.json         # an app's tree
whittle-apps micro view containers tree.json           # give it a new one, checked first
whittle-apps micro check tree.json                     # check a tree without keeping it
```

A tree is data, never code: whittle-apps checks every type, prop and path before keeping it, and the page draws text as text. Every tree needs a `result`, so the model's answer always has somewhere to go. The gallery at `http://127.0.0.1:4749/kit` shows every component.

Pages follow the Mac's light or dark setting. The `theme` component, at the top of every page, switches between System, Light and Dark, and the browser keeps the choice for every app.

An app is one JSON file in `~/.local/share/whittle-apps/micro`. When a command would change something, the page shows what would run, and runs it with `--yes` only once you agree. The server listens on 127.0.0.1 only, answers only a Host of 127.0.0.1 or localhost on its port, turns away other sites' Origin, and runs nothing without a key it makes each time it starts, which only its own pages carry. It stops after an hour unused (`whittle-apps micro serve --idle MINUTES`).

`cli/` is the `whittle-apps` command: a Mix project packed by [Ampoule](https://github.com/filipecabaco/ampoule) into one file, so nobody needs Elixir to run it. Its sandbox (`cli/ampoule.toml`) lets it start only `whittle` and `open`, listen only on 4749, and see only `~/.local/share/whittle-apps`, `~/.whittle`, and the folder it starts in, read-only, so `view` and `check` can read a tree. To work on it: `cd cli && mix test`, and `MIX_ENV=prod ampoule release` to pack it.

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

`whittle-apps micro` uses `run --json` (with `--model`, `--file`, `--command`, `--target`, `--repo`, `--count` and `--yes`), `list --json`, and `run --why --json`, `{model, why, needs}`, to decide which model an app asks, and `whittle acp` for the large model: its session lists the small models, each with a request it takes, and a prompt that starts with `/large` goes to the large model. Whittle's README doesn't list `--why --json` as stable yet.

## The website

`site/` builds into `docs/` with `elixir site/build.exs`; the commands and widgets it lists are read from `raycast/package.json`. It shares Whittle's design (Whittle's `DESIGN.md`). CI (`.github/workflows/ci.yml`) checks the extension, tests `whittle-apps` and builds the site on every push. On `main` it packs `raycast/` as `whittle-raycast.tar.gz` and `cli/` with Ampoule as `whittle-apps-aarch64-darwin`, each with its SHA-256, releases them as `v0.1.N` (N is the run number), then publishes the site, with `install.sh`, to GitHub Pages. Pages must be set to deploy from GitHub Actions in the repository's settings.

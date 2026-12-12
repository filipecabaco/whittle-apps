const { Action, ActionPanel, Alert, Icon, List, Toast, confirmAlert, showToast } = require("@raycast/api");
const { createElement: h, useEffect, useState } = require("react");
const { micro, openMicro } = require("./shared.js");

const LOOKS = { board: "Board", ask: "Ask", paste: "Paste" };
const ICONS = { board: Icon.AppWindowGrid2x2, ask: Icon.SpeechBubble, paste: Icon.Clipboard };

// Micro apps: what's typed in the search bar becomes one, and each opens in the browser.
exports.default = function Apps() {
  const [state, setState] = useState({ apps: [], loading: true });
  const [text, setText] = useState("");

  const refresh = () =>
    micro(["list", "--json"]).then(
      (apps) => setState({ apps, loading: false }),
      (error) => setState({ apps: [], loading: false, error: error.message }),
    );
  useEffect(() => void refresh(), []);

  async function make(request) {
    const toast = await showToast({ style: Toast.Style.Animated, title: "Making it…", message: "Whittle is picking the model" });
    try {
      const app = await micro(["make", "--json", "--", request]);
      Object.assign(toast, { style: Toast.Style.Success, title: `Made ${app.name}`, message: `Asks ${app.model}` });
      setText("");
      await refresh();
      openMicro(app.name);
    } catch (error) {
      Object.assign(toast, { style: Toast.Style.Failure, title: "Couldn't make that", message: error.message });
    }
  }

  async function remove(app) {
    const options = { title: `Remove ${app.name}?`, primaryAction: { title: "Remove", style: Alert.ActionStyle.Destructive } };
    if (!(await confirmAlert(options))) return;
    try {
      await micro(["remove", app.name], { json: false });
      await refresh();
    } catch (error) {
      await showToast({ style: Toast.Style.Failure, title: "Couldn't remove it", message: error.message });
    }
  }

  const typed = text.trim();
  const makeIt = typed ? h(Action, { key: "make", title: "Make App", icon: Icon.Wand, onAction: () => make(typed) }) : null;
  const shown = state.apps.filter((app) => !typed || `${app.name} ${app.title} ${app.model}`.toLowerCase().includes(typed.toLowerCase()));

  return h(
    List,
    { isLoading: state.loading, searchText: text, onSearchTextChange: setText, filtering: false, searchBarPlaceholder: "Find an app, or describe a new one" },
    h(List.EmptyView, {
      icon: Icon.Wand,
      title: state.error ? "Couldn't load your apps" : typed ? `Make an app: ${typed}` : "Describe an app",
      description: state.error ?? (typed ? "Press Return. Whittle picks the model on this Mac that takes it." : "Such as: which docker containers are running"),
      actions: makeIt ? h(ActionPanel, null, makeIt) : null,
    }),
    shown.map((app) =>
      h(List.Item, {
        key: app.name,
        title: app.title,
        subtitle: app.name,
        icon: ICONS[app.block] ?? Icon.AppWindow,
        accessories: [{ tag: LOOKS[app.block] ?? app.block }, { text: app.model }],
        actions: h(
          ActionPanel,
          null,
          h(Action, { title: "Open App", icon: Icon.Globe, onAction: () => openMicro(app.name) }),
          makeIt,
          h(Action.CopyToClipboard, { title: "Copy Command", content: `whittle-apps micro open ${app.name}` }),
          h(Action, { title: "Remove App", icon: Icon.Trash, style: Action.Style.Destructive, onAction: () => remove(app) }),
        ),
      }),
    ),
  );
};

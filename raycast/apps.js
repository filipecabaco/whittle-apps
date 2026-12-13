const { Action, ActionPanel, Alert, Icon, List, Toast, confirmAlert, showToast } = require("@raycast/api");
const { createElement: h, useEffect, useState } = require("react");
const { SLOTS, assign, assistant, slots, unassign } = require("./shared.js");

const LOOKS = { board: "Board", ask: "Ask", paste: "Paste" };
const ICONS = { board: Icon.AppWindowGrid2x2, ask: Icon.SpeechBubble, paste: Icon.Clipboard };

// Opens the assistant: its app if it's installed, otherwise the browser.
async function openAssistant() {
  try {
    await assistant.open();
  } catch (error) {
    await showToast({ style: Toast.Style.Failure, title: "Couldn't open the assistant", message: error.message });
  }
}

async function openWidget(name) {
  try {
    await assistant.openWidget(name);
  } catch (error) {
    await showToast({ style: Toast.Style.Failure, title: "Couldn't open it", message: error.message });
  }
}

// Puts a widget in one of the four Raycast widgets, Assistant 1 to 4.
function SlotMenu({ widget, done = () => {} }) {
  const now = slots();
  const put = async (n) => {
    assign(n, widget);
    done();
    await showToast({ style: Toast.Style.Success, title: `${widget} is in Assistant ${n}`, message: "Add it from Manage Widgets, if it isn't there yet." });
  };
  return h(
    ActionPanel.Submenu,
    { title: "Put in Raycast Widget", icon: Icon.AppWindowGrid2x2 },
    SLOTS.map((n) => h(Action, { key: n, title: `Assistant ${n}${now[n] ? `: ${now[n]}` : ": empty"}`, onAction: () => put(n) })),
  );
}

// The panel's widgets. What's typed in the search bar can become a new one.
// Opened from an empty Raycast widget, `slot` is that one.
exports.default = function Widgets({ launchContext: from = {} }) {
  const [state, setState] = useState({ widgets: [], loading: true });
  const [shown, setShown] = useState(slots);
  const [text, setText] = useState("");

  const refresh = () =>
    assistant.widgets().then(
      (widgets) => setState({ widgets, loading: false }),
      (error) => setState({ widgets: [], loading: false, error: error.message }),
    );
  useEffect(() => void refresh(), []);
  const reread = () => setShown(slots());

  async function make(request) {
    const toast = await showToast({ style: Toast.Style.Animated, title: "Making it…", message: "Whittle is picking the model" });
    try {
      const widget = await assistant.make(request);
      if (from.slot) assign(from.slot, widget.name);
      reread();
      Object.assign(toast, { style: Toast.Style.Success, title: `Made ${widget.name}`, message: `Asks ${widget.model}. It's on the panel.` });
      setText("");
      await refresh();
    } catch (error) {
      Object.assign(toast, { style: Toast.Style.Failure, title: "Couldn't make that", message: error.message });
    }
  }

  async function remove(widget) {
    const options = {
      title: `Remove ${widget.name}?`,
      message: "It goes from the panel and from Raycast.",
      primaryAction: { title: "Remove", style: Alert.ActionStyle.Destructive },
    };
    if (!(await confirmAlert(options))) return;
    try {
      await assistant.remove(widget.name);
      unassign(widget.name);
      reread();
      await refresh();
    } catch (error) {
      await showToast({ style: Toast.Style.Failure, title: "Couldn't remove it", message: error.message });
    }
  }

  const typed = text.trim();
  const makeIt = typed ? h(Action, { key: "make", title: "Make Widget", icon: Icon.Wand, onAction: () => make(typed) }) : null;
  const found = state.widgets.filter((w) => !typed || `${w.name} ${w.title} ${w.model}`.toLowerCase().includes(typed.toLowerCase()));
  const inSlot = (name) => SLOTS.find((n) => shown[n] === name);

  return h(
    List,
    {
      isLoading: state.loading,
      searchText: text,
      onSearchTextChange: setText,
      filtering: false,
      navigationTitle: from.slot ? `Choose for Assistant ${from.slot}` : undefined,
      searchBarPlaceholder: "Find a widget, or describe a new one",
    },
    h(List.EmptyView, {
      icon: Icon.Wand,
      title: state.error ? "Couldn't load your widgets" : typed ? `Make a widget: ${typed}` : "Describe a widget",
      description: state.error ?? (typed ? "Press Return. Whittle picks the model on this Mac that takes it." : "Such as: which docker containers are running"),
      actions: makeIt ? h(ActionPanel, null, makeIt) : null,
    }),
    found.map((w) => {
      const slot = inSlot(w.name);
      const accessories = [{ tag: LOOKS[w.block] ?? w.block }, { text: w.model }];
      if (slot) accessories.unshift({ tag: `Assistant ${slot}` });
      if (w.hidden) accessories.unshift({ text: "hidden" });
      if (w.panel_name) accessories.unshift({ text: w.panel_name });

      return h(List.Item, {
        key: w.name,
        title: w.title,
        subtitle: w.name,
        icon: ICONS[w.block] ?? Icon.AppWindow,
        accessories,
        actions: h(
          ActionPanel,
          null,
          from.slot
            ? h(Action, {
                title: `Put in Assistant ${from.slot}`,
                icon: Icon.AppWindowGrid2x2,
                onAction: () => (assign(from.slot, w.name), reread(), showToast({ style: Toast.Style.Success, title: `${w.name} is in Assistant ${from.slot}` })),
              })
            : null,
          h(Action, { title: "Show in Assistant", icon: Icon.AppWindow, onAction: openAssistant }),
          h(Action, { title: "Open on Its Own Page", icon: Icon.Globe, onAction: () => openWidget(w.name) }),
          h(SlotMenu, { widget: w.name, done: reread }),
          slot
            ? h(Action, { title: `Take Out of Assistant ${slot}`, icon: Icon.XMarkCircle, onAction: () => (assign(slot, null), reread()) })
            : null,
          makeIt,
          h(Action.CopyToClipboard, { title: "Copy Command", content: `whittle-assistant widget open ${w.name}` }),
          h(Action, { title: "Remove Widget", icon: Icon.Trash, style: Action.Style.Destructive, onAction: () => remove(w) }),
        ),
      });
    }),
  );
};

exports.SlotMenu = SlotMenu;
exports.openAssistant = openAssistant;
exports.openWidget = openWidget;

const { Action, ActionPanel, Form, Toast, popToRoot, showToast } = require("@raycast/api");
const { createElement: h, useEffect, useState } = require("react");
const { SLOTS, assign, assistant, slots } = require("./shared.js");

// Makes one of the assistant's widgets, and can show it in a Raycast widget, Assistant 1 to 4.
// Opened from an empty Raycast widget, it starts with that one.
exports.default = function MakeWidget({ arguments: given = {}, launchContext: from = {} }) {
  const asked = given.request?.trim() ?? "";
  const now = slots();
  const empty = SLOTS.find((n) => !now[n]);
  const [slot, setSlot] = useState(from.slot || given.slot || empty || "");
  const [request, setRequest] = useState(asked);
  const [problem, setProblem] = useState();
  const [busy, setBusy] = useState(false);

  async function make(text, into) {
    setBusy(true);
    const toast = await showToast({ style: Toast.Style.Animated, title: "Making it…", message: "Whittle is picking the model" });
    try {
      const widget = await assistant.make(text);
      if (into) assign(into, widget.name);
      // Raycast's widgets only show while the search is empty. A HUD would close the window.
      await popToRoot({ clearSearchBar: true });
      await showToast({
        style: Toast.Style.Success,
        title: `Made ${widget.name}`,
        message: into ? `It's on the panel and in Assistant ${into}. Not there? Use Manage Widgets.` : "It's on the panel.",
      });
    } catch (error) {
      Object.assign(toast, { style: Toast.Style.Failure, title: "Couldn't make that", message: error.message });
      setBusy(false);
    }
  }

  useEffect(() => {
    // With all four in use and none chosen, which to replace isn't ours to guess.
    if (asked && (from.slot || given.slot || empty)) make(asked, from.slot || given.slot || empty);
  }, []);

  function submit() {
    const text = request.trim();
    if (text) make(text, slot);
    else setProblem("What should it show?");
  }

  return h(
    Form,
    { isLoading: busy, actions: busy ? null : h(ActionPanel, null, h(Action.SubmitForm, { title: "Make Widget", onSubmit: submit })) },
    h(Form.TextField, {
      id: "request",
      title: "Show",
      placeholder: "battery and disk",
      value: request,
      error: problem,
      onChange: (text) => (setRequest(text), setProblem(undefined)),
    }),
    h(
      Form.Dropdown,
      { id: "slot", title: "In Raycast", value: slot, onChange: setSlot, info: "Every widget goes on the assistant's panel. This also shows it in one of Raycast's." },
      h(Form.Dropdown.Item, { value: "", title: "Only on the panel" }),
      SLOTS.map((n) => h(Form.Dropdown.Item, { key: n, value: n, title: `Assistant ${n}: ${now[n] || "empty"}` })),
    ),
  );
};

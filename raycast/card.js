const { Action, ActionPanel, Icon, LaunchType, Widget, launchCommand } = require("@raycast/api");
const { createElement: h, useEffect, useRef, useState } = require("react");
const { look } = require("./control.js");
const { assign, assistant, same, slots } = require("./shared.js");

const LOOK = 5_000;
const LINES = 12;

const oneLine = (text) => String(text ?? "").replace(/\s+/g, " ").trim();

// One of the four Raycast widgets, Assistant 1 to 4. It shows the answer of the assistant's widget put in it.
// Only a board runs here, as it asks the same thing each time. Nothing here agrees to a change.
function Card({ slot }) {
  const [name, setName] = useState(() => slots()[slot]);
  const [shown, setShown] = useState();
  const last = useRef({});

  async function read(force) {
    const want = slots()[slot];
    setName(want);
    if (!want) return setShown(undefined);

    const seen = last.current;
    if (!force && want === seen.name && Date.now() < seen.due) return;

    // What the widget is, once for each one put here.
    if (want !== seen.name || !seen.widget) {
      const widgets = await assistant.widgets().catch(() => null);
      seen.widget = widgets?.find((w) => w.name === want) ?? (widgets ? null : undefined);
      seen.name = want;
    }

    const widget = seen.widget;
    let next;
    if (widget === null) next = { gone: true };
    else if (widget && widget.block !== "board") next = { typed: widget };
    else
      next = await assistant.run(want).then(
        (result) => ({ result }),
        (error) => ({ error: error.message }),
      );

    seen.due = Date.now() + Math.max(10, widget?.every ?? 30) * 1000;
    // Only an answer that changed is drawn again, so a widget that ticks doesn't redraw for nothing.
    setShown((now) => same(now, next));
  }

  useEffect(() => {
    let timer;
    let stopped = false;
    // Waits for each answer, so a slow one can't pile up.
    const tick = async () => {
      await read(false);
      if (!stopped) timer = setTimeout(tick, LOOK);
    };
    tick();
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, []);

  const launch = (command) => launchCommand({ name: command, type: LaunchType.UserInitiated, context: { slot: String(slot) } });
  const actions = h(
    ActionPanel,
    null,
    name ? h(Action, { title: "Show in Assistant", icon: Icon.AppWindow, onAction: () => assistant.open().catch(() => {}) }) : null,
    name ? h(Action, { title: "Open on Its Own Page", icon: Icon.Globe, onAction: () => assistant.openWidget(name).catch(() => {}) }) : null,
    name ? h(Action, { title: "Run Again", icon: Icon.ArrowClockwise, onAction: () => read(true) }) : null,
    h(Action, { title: "Choose a Widget", icon: Icon.AppWindowGrid2x2, onAction: () => launch("apps") }),
    h(Action, { title: "Make a Widget", icon: Icon.Wand, onAction: () => launch("make-widget") }),
    name
      ? h(Action, {
          title: "Empty This Raycast Widget",
          icon: Icon.Trash,
          onAction: () => {
            assign(String(slot), null);
            read(true);
          },
        })
      : null,
  );

  const isLoading = Boolean(name) && !shown;
  const result = shown?.result;
  const state = (title, subtitle) => h(Widget.EmptyState, { title, subtitle });

  if (!name) return h(Widget.List, { isLoading: false, actions, layout: "rows" }, state(`Assistant ${slot} is empty`, "Fill it with Make a Widget, or Widgets → Put in Raycast Widget"));
  if (shown?.gone) return h(Widget.List, { isLoading: false, actions, layout: "rows" }, state(`${name} isn't a widget any more`, "Choose another with Widgets"));
  if (shown?.typed) return h(Widget.Status, { isLoading: false, actions, title: shown.typed.title, subtitle: "Takes what you type. Open it in the assistant." });
  if (shown?.error || result?.status === "error")
    return h(Widget.List, { isLoading: false, actions, layout: "rows" }, state("Couldn't read this", shown.error ?? result.why));
  if (result?.status === "ask") return h(Widget.Status, { isLoading: false, actions, title: "It would change something", subtitle: "Open it in the assistant to see what." });
  if (result?.status === "choose") return h(Widget.Status, { isLoading: false, actions, title: "It asks which one", subtitle: "Open it in the assistant to choose." });

  // Rows, such as containers or pull requests: the tag says how each is.
  const rows = result?.view?.rows;
  if (rows)
    return h(
      Widget.List,
      { isLoading, actions, layout: "rows" },
      state("Nothing to show", name),
      rows.slice(0, LINES).map((row, i) => {
        const { color } = look(row.tag);
        return h(Widget.List.Item, {
          key: `${i}`,
          title: oneLine(row.title),
          subtitle: row.subtitle ? oneLine(row.subtitle) : undefined,
          accessories: row.tag ? [{ text: color ? { value: row.tag, color } : row.tag }] : [],
        });
      }),
    );

  // Words: an answer, or what a command printed, a line each.
  const text = String(result?.answer ?? result?.output ?? "");
  const lines = text.split("\n").map(oneLine).filter(Boolean).slice(0, LINES);
  return h(
    Widget.List,
    { isLoading, actions, layout: "rows" },
    state("Nothing to show", name),
    lines.map((line, i) => h(Widget.List.Item, { key: `${i}`, title: line })),
  );
}

exports.Card = Card;

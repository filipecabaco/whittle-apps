const { Action, ActionPanel, Detail, Form, Icon, Toast, showToast, useNavigation } = require("@raycast/api");
const { createElement: h, useEffect, useState } = require("react");
const { SlotMenu, openAssistant } = require("./apps.js");
const { Result } = require("./control.js");
const { load, missedActions } = require("./missed.js");
const { ask, assistant, remember, whittle } = require("./shared.js");

const LONGEST = 2000;

// A message to the assistant. With a model or a file chosen, it goes straight to Whittle instead.
// `history` is the conversation so far, when this is a reply.
function Ask({ history = [] }) {
  const { push } = useNavigation();
  const [models, setModels] = useState([]);
  const first = history.length === 0;

  useEffect(() => {
    // Without the list, Whittle can still pick for itself.
    if (first) whittle(["list", "--json"]).then((all) => setModels(all.filter((m) => !m.draft && m.kind !== "tool")), () => {});
  }, []);

  function submit({ request, model, files }) {
    const text = request.trim();
    if (!text) return;
    if (model || files?.[0]) push(h(Answer, { request: text, model, file: files?.[0] }));
    else push(h(Reply, { text, history }));
  }

  return h(
    Form,
    { actions: h(ActionPanel, null, h(Action.SubmitForm, { title: first ? "Ask" : "Reply", onSubmit: submit })) },
    h(Form.TextArea, { id: "request", title: first ? "Request" : "Reply", placeholder: "Which docker containers are running" }),
    first
      ? h(Form.FilePicker, {
          id: "files",
          title: "About This File",
          allowMultipleSelection: false,
          info: "Whittle looks at the start of it. This goes straight to Whittle, not the assistant.",
        })
      : null,
    first
      ? h(
          Form.Dropdown,
          { id: "model", title: "Model", defaultValue: "", info: "Choosing one goes straight to Whittle, not the assistant." },
          h(Form.Dropdown.Item, { value: "", title: "The Assistant Picks" }),
          models.map((m) => h(Form.Dropdown.Item, { key: m.name, value: m.name, title: m.name })),
        )
      : null,
  );
}

// What the reply says, for the next message's history.
const said = (reply) => String(reply.text || reply.result?.answer || reply.result?.output || reply.result?.why || "").slice(0, LONGEST);

// Keeps answers for the Recent Answers widget. What a command showed soon goes out of date, so it isn't kept.
function keep(text, reply) {
  if (reply.kind !== "answer") return;
  if (reply.text) remember({ request: text, answer: reply.text, model: reply.model });
  else if (reply.result && !reply.result.status && reply.result.answer) remember({ request: text, answer: String(reply.result.answer), model: reply.result.model ?? reply.model });
}

async function pin(what) {
  const toast = await showToast({ style: Toast.Style.Animated, title: "Pinning it…" });
  try {
    const widget = await assistant.pin(what);
    Object.assign(toast, { style: Toast.Style.Success, title: `Pinned ${widget.name}`, message: "It's on the panel. Put it in Raycast from Widgets." });
  } catch (error) {
    Object.assign(toast, { style: Toast.Style.Failure, title: "Couldn't pin it", message: error.message });
  }
}

// The assistant's reply to one message.
function Reply({ text, history }) {
  const [reply, setReply] = useState();

  useEffect(() => {
    const stop = new AbortController();
    assistant.chat(text, history, { signal: stop.signal }).then(
      (next) => {
        if (stop.signal.aborted) return;
        setReply(next);
        keep(text, next);
      },
      (error) => !stop.signal.aborted && setReply({ error: error.message }),
    );
    return () => stop.abort();
  }, [text]);

  if (!reply) return h(Detail, { isLoading: true, markdown: "Thinking…" });

  const next = [...history, { role: "you", text }, { role: "whittle", text: said(reply) }];
  const actions = [
    reply.pin ? h(Action, { key: "pin", title: "Pin to Panel", icon: Icon.Pin, onAction: () => pin(reply.pin) }) : null,
    h(Action.Push, { key: "reply", title: "Reply", icon: Icon.SpeechBubble, target: h(Ask, { history: next }) }),
    h(Action, { key: "assistant", title: "Continue in Assistant", icon: Icon.AppWindow, onAction: openAssistant }),
    h(Action.Push, { key: "again", title: "Ask Something Else", icon: Icon.Pencil, target: h(Ask) }),
  ].filter(Boolean);

  if (reply.error) return h(NoAnswer, { request: text, why: reply.error, again: actions });

  // A widget made, or one that looks new.
  if (reply.widget)
    return h(Detail, {
      markdown: reply.text ?? `${reply.widget.name} is on the panel.`,
      metadata: h(
        Detail.Metadata,
        null,
        h(Detail.Metadata.Label, { title: "Widget", text: reply.widget.name }),
        h(Detail.Metadata.Label, { title: "Asks", text: reply.widget.model }),
      ),
      actions: h(
        ActionPanel,
        null,
        h(Action, { key: "show", title: "Show in Assistant", icon: Icon.AppWindow, onAction: openAssistant }),
        h(SlotMenu, { key: "slot", widget: reply.widget.name }),
        ...actions.filter((a) => a.key !== "assistant"),
      ),
    });

  // A small model's answer: Whittle's result, drawn as Run a Command draws it.
  if (reply.result) return h(Result, { first: reply.result, request: text, extra: actions });

  // The large model's words. What it drew with them only the assistant shows.
  const drawn = reply.view ? "\n\n---\n\nIt drew this too. Continue in Assistant to see it." : "";
  return h(Detail, {
    markdown: `${reply.text || "No words, only a drawing."}${drawn}`,
    metadata: h(
      Detail.Metadata,
      null,
      h(Detail.Metadata.Label, { title: "You asked", text: text }),
      h(Detail.Metadata.Label, { title: "Answered by", text: reply.model === "large" ? "Whittle's large model" : String(reply.model ?? "") }),
    ),
    actions: h(ActionPanel, null, h(Action.CopyToClipboard, { key: "copy", title: "Copy Answer", content: reply.text ?? "" }), ...actions),
  });
}

// Straight to Whittle, with the model or file someone chose.
function Answer({ request, model, file }) {
  const [result, setResult] = useState();

  useEffect(() => {
    const stop = new AbortController();
    ask({ request, model, file, signal: stop.signal }).then(
      (reply) => {
        if (stop.signal.aborted) return;
        setResult(reply);
        // What a command showed soon goes out of date, so it isn't kept.
        if (!reply.status) remember({ ...reply, request });
      },
      (error) => {
        if (!stop.signal.aborted) setResult({ error: error.message });
      },
    );
    return () => stop.abort();
  }, [request, model, file]);

  const again = [h(Action.Push, { key: "again", title: "Ask Something Else", icon: Icon.Pencil, target: h(Ask) })];

  if (!result) return h(Detail, { isLoading: true, markdown: "Thinking…" });
  if (result.error) return h(NoAnswer, { request, why: result.error, again });

  // A command, or a chain of models, which may ask before it changes something.
  if (result.status) return h(Result, { first: result, request, file });

  // A fence longer than any the answer could contain, so it's shown exactly.
  const fence = "`".repeat(Math.max(3, ...(result.answer.match(/`+/g) ?? []).map((run) => run.length + 1)));

  return h(Detail, {
    markdown: `${fence}\n${result.answer}\n${fence}`,
    metadata: h(
      Detail.Metadata,
      null,
      h(Detail.Metadata.Label, { title: "You asked", text: request }),
      h(Detail.Metadata.Label, { title: "Answered by", text: result.model }),
      h(Detail.Metadata.Label, { title: "Before you run it", text: "Read it. Small models get things wrong." }),
    ),
    actions: h(ActionPanel, null, h(Action.CopyToClipboard, { title: "Copy Answer", content: result.answer }), ...again),
  });
}

// If no model was right for it, Whittle has noted it, and something can be done about that.
function NoAnswer({ request, why, again }) {
  const [found, setFound] = useState();
  const [done, setDone] = useState(false);

  useEffect(() => {
    const same = request.split(/\s+/).join(" ").toLowerCase();
    load().then(([groups, models]) => {
      const group = groups.find((g) => g.some((miss) => miss.request.toLowerCase() === same));
      if (group) setFound({ group, models, miss: group.find((miss) => miss.request.toLowerCase() === same) });
    }, () => {});
  }, [request]);

  return h(Detail, {
    markdown: `# No answer\n\n${why}`,
    actions: h(ActionPanel, null, found && !done ? missedActions({ ...found, done: () => setDone(true) }) : null, ...again),
  });
}

exports.default = function Command({ arguments: given }) {
  const request = given?.request?.trim();
  return request ? h(Reply, { text: request, history: [] }) : h(Ask, {});
};

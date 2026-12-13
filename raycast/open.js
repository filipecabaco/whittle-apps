const { Toast, showHUD, showToast } = require("@raycast/api");
const { assistant } = require("./shared.js");

// Opens Whittle Assistant: its app if it's installed, otherwise the browser, starting it if it isn't running.
exports.default = async function Open() {
  try {
    await assistant.open();
    await showHUD("Opening Whittle Assistant");
  } catch (error) {
    await showToast({ style: Toast.Style.Failure, title: "Couldn't open the assistant", message: error.message });
  }
};

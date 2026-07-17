import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { fileURLToPath } from "node:url";
import { dirname, resolve } from "node:path";

const extensionDir = dirname(fileURLToPath(import.meta.url));
const eventScript = resolve(extensionDir, "../scripts/agent-event.sh");

export default function (pi: ExtensionAPI) {
  async function report(event: "working" | "done" | "idle" | "clear"): Promise<void> {
    // The extension may be loaded in print/RPC use outside tmux. In that case,
    // there is no pane to report and the integration should remain invisible.
    if (!process.env.TMUX_PANE) return;

    const args = event === "clear" ? ["clear"] : [event, "pi"];
    const result = await pi.exec(eventScript, args, { timeout: 5000 });
    if (result.code !== 0) {
      // Avoid writing to the Pi transcript or opening UI. Extension errors are
      // diagnostic only and must never interfere with an agent turn.
      console.error(`tmux-agent-inbox: event '${event}' failed: ${result.stderr.trim()}`);
    }
  }

  pi.on("session_start", async () => {
    await report("idle");
  });

  pi.on("agent_start", async () => {
    await report("working");
  });

  // agent_end may be followed by retry, compaction, or queued work. Pi's
  // agent_settled event is the correct completion boundary for an inbox.
  pi.on("agent_settled", async (_event, ctx) => {
    if (ctx.isIdle()) await report("done");
  });

  pi.on("session_shutdown", async () => {
    await report("clear");
  });
}

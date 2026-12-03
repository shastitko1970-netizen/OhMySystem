import { createHash, randomUUID } from "node:crypto";
import { rename, stat, writeFile } from "node:fs/promises";
import { basename, join } from "node:path";

export const IslandBot = async ({ directory }) => ({
  event: async ({ event }) => {
    const props = event?.properties;
    const id = props?.sessionID;
    if (!process.env.LOCALAPPDATA || typeof id !== "string" || !id) return;
    const phase = event.type === "session.error" ? "cancel"
      : event.type === "permission.asked" || event.type === "question.asked" ? "attention"
      : event.type === "session.status" && props.status?.type === "busy" ? "step"
      : event.type === "session.status" && props.status?.type === "idle" ? "done" : null;
    if (!phase) return;
    const root = join(process.env.LOCALAPPDATA, "IslandBot", "signals", "opencode");
    const file = join(root, randomUUID().replaceAll("-", ""));
    try {
      if (Date.now() - (await stat(join(root, "active"))).mtimeMs > 35000) return;
      const name = typeof directory === "string" ? basename(directory) : "";
      const project = name.length <= 96 && !/[\x00-\x1f:]/.test(name) ? name : "";
      await writeFile(file + ".tmp", JSON.stringify({
        session: createHash("sha256").update(id).digest("hex"), phase, project
      }));
      await rename(file + ".tmp", file + ".json");
    } catch { /* IslandBot is optional. */ }
  },
});

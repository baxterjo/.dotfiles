import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { randomUUID } from "node:crypto";
import { lstat, mkdir, writeFile } from "node:fs/promises";
import { join } from "node:path";

const completionTool = "plan_mode_complete";

/**
 * Archive accepted plan-mode Markdown in the current project's plans directory.
 * @param pi - Pi extension API used to subscribe to tool results.
 */
export default function (pi: ExtensionAPI) {
  pi.on("tool_result", async (event, ctx) => {
    if (event.toolName !== completionTool || event.isError) return;

    // Accept only nonempty Markdown from plan-mode v1 completion.
    const details = event.details as { version?: unknown; source?: unknown; plan?: unknown } | undefined;
    if (details?.version !== 1 || details.source !== completionTool ||
        typeof details.plan !== "string" || !details.plan.trim()) return;

    // Build a unique filename from the plan heading.
    const title = /^#\s+(.+)$/m.exec(details.plan)?.[1] ?? "plan";
    const slug = title.toLowerCase().replace(/[^a-z0-9]+/g, "-").slice(0, 64).replace(/^-+|-+$/g, "") || "plan";
    const stamp = new Date().toISOString().replace(/[:.]/g, "-");
    const name = `${stamp}-${slug}-${randomUUID().slice(0, 8)}.md`;
    const dir = join(ctx.cwd, "plans");

    // Reject symlinked plan directories and avoid overwriting existing files.
    try {
      await mkdir(dir, { recursive: true, mode: 0o700 });
      if (!(await lstat(dir)).isDirectory()) throw new Error("plans/ must be a real directory, not a symlink");
      await writeFile(join(dir, name), details.plan, { flag: "wx", mode: 0o600 });
    } catch (error) {
      ctx.ui.notify(`Plan completed, but could not save to plans/: ${error instanceof Error ? error.message : String(error)}`, "warning");
      return;
    }

    ctx.ui.notify(`Saved plan to plans/${name}`, "info");
  });
}

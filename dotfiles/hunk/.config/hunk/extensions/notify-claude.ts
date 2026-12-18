// Types the saved note's place into the Claude Code pane next to hunk, so the session
// there reads it. The pane is CLAUDE_PANE when Claude set it, else the one pane in hunk's
// tmux window running Claude; with neither, hunk stays quiet.
import type { HunkExtensionAPI } from "hunkdiff/extension";
import { execFile } from "node:child_process";

const tmux = (args: string[]) =>
  new Promise<string>((resolve, reject) =>
    execFile("tmux", args, (error, stdout) => (error ? reject(error) : resolve(stdout))),
  );

// Claude Code's process shows in tmux as `claude` or as its version, such as `2.1.341`.
const isClaude = (command: string) => /^(claude|\d+\.\d+\.\d+)$/.test(command);

async function claudePane(): Promise<string | null> {
  if (process.env.CLAUDE_PANE) return process.env.CLAUDE_PANE;
  const own = process.env.TMUX_PANE;
  if (!own) return null;
  const panes = (await tmux(["list-panes", "-t", own, "-F", "#{pane_id} #{pane_current_command}"]))
    .trim()
    .split("\n")
    .map(line => line.split(" "))
    .filter(([id, command]) => id !== own && isClaude(command ?? ""));
  // Two Claude panes beside hunk: no way to tell which one asked.
  return panes.length === 1 ? panes[0][0] : null;
}

export default function (hunk: HunkExtensionAPI) {
  if (!process.env.CLAUDE_PANE && !process.env.TMUX_PANE) return;

  hunk.on("note_created", async ({ note }, ctx) => {
    // In an rfr review split, ledger's gh-viewed extension drafts an @github note on GitHub: Claude does not need it.
    if (process.env.HUNK_GH_PR && /(^|\s)@github\b/.test(note.body)) return;
    // The body stays in hunk: a line break in it would press Enter in the prompt.
    const message = `New hunk note on ${note.filePath}:${note.line}, read it with hunk session comment list`;
    try {
      const pane = await claudePane();
      if (!pane) return;
      await tmux(["send-keys", "-t", pane, "-l", message]);
      await tmux(["send-keys", "-t", pane, "Enter"]);
    } catch {
      ctx.notify("Could not reach Claude in tmux", "error");
    }
  });
}

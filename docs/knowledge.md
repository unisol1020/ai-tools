# Project knowledge

The helper deliberately has a small interface. Personal projects can search and save a single fact. Team projects can search, and optionally read a published code map. There is no transcript import, background recall, automatic save, deletion or shared write in this interface.

## Bind a checkout

Keep a private `~/.local/ai-tools/projects.json` outside Git. Set file permissions to 0600. The sample below uses fictional projects. Replace the paths, origins, project names and endpoint with your own trusted values. Never put a token here.

```json
{
  "team": "example-team",
  "url": "https://gateway.example.org/mcp",
  "excluded": ["/home/me/scratch"],
  "projects": {
    "/home/me/src/notes": {
      "origin": "example-person/notes",
      "store": "personal",
      "wing": "notes"
    },
    "/home/me/work/shop": {
      "origin": "example-team/shop",
      "store": "caddie",
      "graph": "shop"
    }
  }
}
```

Use the absolute, physical **main checkout** path and the lowercase GitHub owner/repository. The helper resolves Git's common directory so linked worktrees follow the same binding. Excluded directories take precedence. Foreign origins, duplicate personal wings, missing bindings and a different checkout with the same basename fail closed. Use a distinct existing wing for each personal project. Moving or renaming a project requires updating the local file.

- Personal lookups use `~/.local/bin/mempalace-mcp`. The helper supplies the wing. Check the existing local installation and its storage configuration before enabling a project.
- Team lookups require the existing `~/.caddie/bin/caddie-scan` and `caddie-headers` helpers. Requests go to the configured HTTPS gateway after scanning. Omit `graph` unless a published map is relevant to this checkout. Only send short, non-sensitive queries.
- For personal use alone, omit the URL and retain a team owner to exclude from personal routing. Projects outside the file stay unavailable.

## Use from a shell

Run inside the intended checkout. Status verifies local routing without contacting a store. For past decisions or bugs, search with up to 250 characters. The helper asks for up to three matches. Check freshness separately.

```sh
ai-knowledge status
ai-knowledge search 'why are retries capped'
ai-knowledge call caddie_graph_status
ai-knowledge call caddie_graph_query '{"question":"Which services consume scheduled jobs?"}'
ai-knowledge call caddie_graph_explain '{"label":"enqueue"}'
ai-knowledge call caddie_graph_path '{"source":"enqueue","target":"dispatch"}'
```

For an explicitly requested personal save, call `mempalace_add_drawer` with `room` and `content`. Include the source of the fact. Keep credentials, raw conversations and customer data out. Do not retry a failed search in another account. Verify claims against current code and tests.

## Use from an MCP client

Register a **project-only** stdio server with its working directory inside the actual checkout. For example, use the absolute path of a trusted Python 3 interpreter and the following argument list.

```json
{
  "command": "/usr/bin/python3",
  "args": ["-IB", "/home/me/.local/bin/ai-knowledge", "serve", "--root", "/home/me/src/notes"]
}
```

Use `project-memory` for personal projects or `caddie` for team projects. Use the main checkout for `--root`. The server checks its working directory against that binding on every list or call. Configure T3 through its MCP server controls and keep unscoped servers disabled.

Each MCP call also requires a `project` argument matching the current checkout's lowercase GitHub owner/repository. For example, a search from the sample notes project takes `{"project":"example-person/notes","query":"retry policy"}`. The helper removes that argument before forwarding the request. The CLI derives the project automatically.

An MCP process stays attached to its launch directory. A shell changing directories cannot move it. **Start a new session or use the CLI when switching repositories.** The Claude guard also compares the hook's current directory with `CLAUDE_PROJECT_DIR` and denies a missing or different binding. Other clients may lack a hook that can check their active directory.

Claude's optional `PreToolUse` hook can run `/absolute/python3 -IB "$HOME/.local/bin/ai-knowledge" guard || exit 2` for the matcher `^mcp__(caddie|mempalace|project[-_]memory)([-_][0-9]+)?__.*`. Add `--work-only` after `guard` in work profiles. Keep the existing Caddie scanner. For a direct native MemPalace tool the hook requires the exact configured wing. For the project server the helper adds it.

These checks reduce accidental mixing. They are not a sandbox for a client with shell or direct storage access. They do not disable provider-native memory, remove existing data or change server-side permissions. Use separate accounts and credentials for hard boundaries.

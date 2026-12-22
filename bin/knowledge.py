#!/usr/bin/env python3
"""Project-bound knowledge tools for MCP clients and local shells."""

import argparse
import http.client
import json
import os
import re
import ssl
import subprocess
import sys
from pathlib import Path
from urllib.parse import urlsplit


HOME = Path.home()
CONFIG = HOME / ".local/ai-tools/projects.json"
SEARCH = "mempalace_search"
SAVE = "mempalace_add_drawer"
GRAPH = {
    "caddie_graph_status": ("Show the published code map's source commit and timestamp.", ()),
    "caddie_graph_query": ("Find cross-application relationships in the published map.", ("question",)),
    "caddie_graph_explain": ("Explain a symbol and its neighbors in the published map.", ("label",)),
    "caddie_graph_path": ("Trace the map between two symbols.", ("source", "target")),
}


class Unavailable(Exception):
    pass


def execute(command, data=None, timeout=10):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    result = subprocess.run(command, input=data or b"", capture_output=True, timeout=timeout, env=env)
    if result.returncode:
        raise Unavailable(f"{Path(command[0]).name} exited with status {result.returncode}")
    return result.stdout


def identity(path):
    def git(*args):
        return execute(["/usr/bin/git", "-C", path, *args]).decode().rstrip("\n")

    common_dir, top = git("rev-parse", "--path-format=absolute", "--git-common-dir", "--show-toplevel").splitlines()
    common = Path(common_dir).resolve(strict=True)
    checkout = Path(top).resolve(strict=True)
    if not path.is_relative_to(checkout) or common.name != ".git":
        raise Unavailable("Unrecognized checkout")
    if checkout != common.parent:
        worktrees = git("worktree", "list", "--porcelain", "-z").split("\0")
        if f"worktree {checkout}" not in worktrees:
            raise Unavailable("Unregistered worktree")
    remote = git("remote", "get-url", "origin")
    match = re.fullmatch(r"(?:git@github\.com:|(?:ssh://git@|https://)github\.com/)([\w.-]+/[\w.-]+)", remote)
    if not match:
        raise Unavailable("Unrecognized repository")
    return str(common.parent), match[1].removesuffix(".git").lower()


def project(path, required=None):
    if not CONFIG.is_file():
        raise Unavailable("No local project bindings configured")
    info = CONFIG.stat()
    if CONFIG.is_symlink() or info.st_uid != os.getuid() or info.st_mode & 0o022:
        raise Unavailable("Check ownership and permissions on projects.json")
    config = json.loads(CONFIG.read_text())
    owner = config["team"].lower()
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", owner):
        raise Unavailable("Invalid team owner")
    if not path or not Path(path).is_absolute():
        raise Unavailable("Expected an absolute working directory")
    current = Path(path).resolve(strict=True)
    if any(current.is_relative_to(Path(p).resolve()) for p in config.get("excluded", [])):
        raise Unavailable("This workspace is excluded")
    root, remote = identity(current)
    entry = config["projects"].get(root)
    if not entry or remote != entry["origin"] or (required and required != root):
        raise Unavailable("No matching project binding")
    store = entry["store"]
    if store == "caddie" and remote.startswith(owner + "/"):
        return {**entry, "url": config["url"]}
    if store == "personal" and not remote.startswith(owner + "/"):
        wing = entry["wing"]
        wings = [item.get("wing") for item in config["projects"].values()]
        if re.fullmatch(r"[a-z0-9][a-z0-9_]{0,119}", wing) and not wing.endswith("_") and wings.count(wing) == 1:
            return entry
    raise Unavailable("Ambiguous memory binding")


def catalog(entry):
    items = {SEARCH: ("Search project history for leads. Recheck claims against the checkout.", ("query",))}
    if entry["store"] == "personal":
        items[SAVE] = ("Save one approved project fact with evidence. Never save a transcript or credentials.", ("room", "content"))
    if entry.get("graph") and entry["store"] == "caddie":
        items.update(GRAPH)
    return items


def definitions(entry):
    for name, (description, keys) in catalog(entry).items():
        fields = {k: {"type": "string", "minLength": 1, "maxLength": 250 if k == "query" else 2000}
                  for k in keys}
        fields["project"] = {"type": "string", "description": "GitHub owner/repo of the current checkout."}
        yield {"name": name, "description": f"{description} Bound to {entry['origin']} only.",
               "inputSchema": {"type": "object", "properties": fields,
                               "required": list(fields), "additionalProperties": False},
               "annotations": {"readOnlyHint": name != SAVE}}


def project_arguments(entry, inputs):
    if not isinstance(inputs, dict) or inputs.get("project") != entry["origin"]:
        raise Unavailable("Wrong or missing project. Use ai-knowledge in the current checkout.")
    return {k: v for k, v in inputs.items() if k != "project"}


def arguments(entry, name, args):
    rule = catalog(entry).get(name)
    if not rule or not isinstance(args, dict) or set(args) != set(rule[1]):
        raise Unavailable("Tool or argument outside this project's scope")
    for key, value in args.items():
        if not isinstance(value, str) or not value.strip() or len(value) > (250 if key == "query" else 2000):
            raise Unavailable("Invalid argument")
    if name in GRAPH:
        return {**args, "repo": entry["graph"]}
    if name == SEARCH:
        args = {**args, "limit": 3}
    if entry["store"] == "personal":
        return {**args, "wing": entry["wing"]}
    return args


def response_message(response):
    media = response.headers.get_content_type()
    limit = 4_000_000
    if media == "application/json":
        data = response.read(limit + 1)
        if len(data) <= limit:
            return json.loads(data)
    if media == "text/event-stream":
        lines = []
        while limit > 0:
            raw = response.readline(limit + 1)
            limit -= len(raw)
            if not raw or limit < 0:
                break
            line = raw.rstrip(b"\r\n")
            if line.startswith(b"data:"):
                lines.append(line[5:].lstrip())
            if not line and lines:
                message = json.loads(b"\n".join(lines))
                if message.get("id") == 1 and "method" not in message:
                    return message
                lines.clear()
    raise Unavailable("Unexpected Caddie response type or size")


def caddie(entry, request):
    url = urlsplit(entry["url"])
    if url.scheme != "https" or not url.hostname or url.geturl() != f"https://{url.hostname}/mcp":
        raise Unavailable("Invalid Caddie endpoint")
    tools = HOME / ".caddie/bin"
    payload = json.dumps({"tool_input": request["params"]["arguments"]}).encode()
    if execute([tools / "caddie-scan", "--hook"], payload).strip():
        raise Unavailable("Unexpected scanner response")
    auth = json.loads(execute([tools / "caddie-headers"]))["Authorization"]
    context = ssl.create_default_context()
    if sys.platform == "darwin" and not context.get_ca_certs():
        context.load_verify_locations("/etc/ssl/cert.pem")
    conn = http.client.HTTPSConnection(url.hostname, timeout=20, context=context)
    try:
        conn.request("POST", "/mcp", json.dumps(request).encode(), {
            "Content-Type": "application/json", "Accept": "application/json, text/event-stream",
            "Authorization": auth,
        })
        response = conn.getresponse()
        if response.status != 200:
            raise Unavailable(f"Caddie returned HTTP {response.status}")
        return response_message(response)
    finally:
        conn.close()


def personal(request):
    binary = HOME / ".local/bin/mempalace-mcp"
    data = execute([binary], json.dumps(request).encode() + b"\n", timeout=45)
    reply = json.loads(data)
    if reply.get("id") != request["id"] or "error" in reply:
        raise Unavailable("MemPalace rejected the request")
    result = reply["result"]
    if result.get("isError") or len(result["content"]) != 1:
        raise Unavailable("Unexpected MemPalace response")
    body = json.loads(result["content"][0]["text"])
    wing = request["params"]["arguments"]["wing"]
    if body.get("error") or body.get("success") is False:
        raise Unavailable("MemPalace reported an error")
    if request["params"]["name"] == SEARCH:
        if body["filters"].get("wing") != wing or any(hit.get("wing") != wing for hit in body["results"]):
            raise Unavailable("MemPalace returned a different project")
    elif body.get("wing", wing) != wing or body.get("success") is not True:
        raise Unavailable("MemPalace did not confirm the requested save")
    return reply


def call(entry, name, args):
    scoped = arguments(entry, name, args)
    request = {"jsonrpc": "2.0", "id": 1, "method": "tools/call",
               "params": {"name": name, "arguments": scoped}}
    reply = caddie(entry, request) if entry["store"] == "caddie" else personal(request)
    if "error" in reply or reply.get("id") != 1:
        raise Unavailable("Knowledge service rejected the request")
    return reply["result"]


def guard(data, work_only):
    entry = project(data["cwd"])
    if project(os.environ.get("CLAUDE_PROJECT_DIR")) != entry:
        raise Unavailable("Project changed. Start a new session or use ai-knowledge in the current checkout.")
    match = re.fullmatch(r"mcp__(caddie|mempalace|project[-_]memory)(?:[_-]\d+)?__(\w+)", data["tool_name"])
    if not match:
        raise Unavailable("Unknown knowledge tool")
    server, name = match.groups()
    inputs = data["tool_input"]
    if entry["store"] == "caddie" and server == "caddie" and name in catalog(entry):
        if "project" in inputs:
            arguments(entry, name, project_arguments(entry, inputs))
            return
        if name not in GRAPH or inputs.get("repo", entry["graph"]) == entry["graph"]:
            return
    if not work_only and entry["store"] == "personal":
        if server == "mempalace" and name in {SEARCH, SAVE} and inputs.get("wing") == entry["wing"]:
            return
        if server in {"project-memory", "project_memory"}:
            arguments(entry, name, project_arguments(entry, inputs))
            return
    raise Unavailable("Use the project-bound ai-knowledge command for this checkout")


def serve(required):
    for line in sys.stdin:
        reply = {"jsonrpc": "2.0", "id": None}
        try:
            request = json.loads(line)
            if "id" not in request:
                continue
            reply["id"] = request["id"]
            method = request["method"]
            params = request.get("params", {})
            if method == "initialize":
                version = params.get("protocolVersion")
                if version not in {"2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"}:
                    version = "2025-11-25"
                reply["result"] = {"protocolVersion": version, "capabilities": {"tools": {}},
                                   "serverInfo": {"name": "project-knowledge", "version": "1.0.0"}}
            elif method == "ping":
                reply["result"] = {}
            elif method == "tools/list":
                reply["result"] = {"tools": list(definitions(project(Path.cwd(), required)))}
            elif method == "tools/call":
                entry = project(Path.cwd(), required)
                inputs = project_arguments(entry, params.get("arguments"))
                reply["result"] = call(entry, params["name"], inputs)
            else:
                reply["error"] = {"code": -32601, "message": "Method not supported"}
        except Exception as error:
            message = str(error) if isinstance(error, Unavailable) else "Knowledge request unavailable"
            reply["error"] = {"code": -32603, "message": message}
        print(json.dumps(reply), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("status")
    commands.add_parser("search").add_argument("query")
    commands.add_parser("serve").add_argument("--root", required=True)
    commands.add_parser("guard").add_argument("--work-only", action="store_true")
    tool = commands.add_parser("call")
    tool.add_argument("name")
    tool.add_argument("arguments", nargs="?", default="{}")
    opts = parser.parse_args()
    try:
        if opts.action == "serve":
            serve(opts.root)
            return
        if opts.action == "guard":
            guard(json.load(sys.stdin), opts.work_only)
            return
        entry = project(Path.cwd())
        if opts.action == "status":
            print(json.dumps({"project": entry["origin"], "store": entry["store"],
                              "tools": list(catalog(entry))}))
            return
        result = (call(entry, SEARCH, {"query": opts.query}) if opts.action == "search"
                  else call(entry, opts.name, json.loads(opts.arguments)))
        print(json.dumps(result, ensure_ascii=False))
        if result.get("isError"):
            sys.exit(1)
    except Exception as error:
        print(str(error) if isinstance(error, Unavailable) else f"Knowledge unavailable ({type(error).__name__})",
              file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()

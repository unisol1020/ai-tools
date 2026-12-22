from contextlib import chdir
import importlib.util
import io
from email.message import Message
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch


ROOT = Path(__file__).resolve().parents[1]


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, ROOT / path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


knowledge = load("knowledge", "bin/knowledge.py")
hooks = load("hooks", "bootstrap/skills/bootstrap/mempalace_hooks.py")


def git(path, *args):
    subprocess.run(["git", "-C", path, *args], check=True, capture_output=True)


class ScopeTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.enterContext(patch.dict(os.environ, {"HOME": str(self.home), "GIT_CONFIG_NOSYSTEM": "1"}))
        self.enterContext(patch.object(knowledge, "HOME", self.home))
        self.config = self.home / ".local/ai-tools/projects.json"
        self.config.parent.mkdir(parents=True)
        self.enterContext(patch.object(knowledge, "CONFIG", self.config))
        self.local = self.repo("one/shop", "owner/shop")
        self.other = self.repo("two/shop", "owner-two/shop")
        self.team = self.repo("work/mono", "team/mono")
        self.data = {"team": "team", "url": "https://example.invalid/mcp", "projects": {
            str(self.local): {"store": "personal", "wing": "shop", "origin": "owner/shop"},
            str(self.other): {"store": "personal", "wing": "other_shop", "origin": "owner-two/shop"},
            str(self.team): {"store": "caddie", "origin": "team/mono", "graph": "mono"},
        }}
        self.save_config()

    def save_config(self):
        self.config.write_text(json.dumps(self.data))
        self.config.chmod(0o600)

    def repo(self, path, slug):
        root = self.home / path
        root.mkdir(parents=True)
        git(root, "init", "-q")
        git(root, "remote", "add", "origin", f"git@github.com:{slug}.git")
        return root

    def test_scopes_and_worktree(self):
        git(self.local, "-c", "user.name=Test", "-c", "user.email=test@example.com",
            "commit", "-q", "--allow-empty", "-m", "base")
        checkout = self.home / "work tree"
        git(self.local, "worktree", "add", "-q", "--detach", checkout)
        (checkout / "src").mkdir()
        self.assertEqual(knowledge.project(checkout / "src", str(self.local))["wing"], "shop")
        self.assertEqual(knowledge.project(self.other)["wing"], "other_shop")
        with self.assertRaises(knowledge.Unavailable):
            knowledge.project(checkout, str(self.team))
        self.data["excluded"] = [str(checkout)]
        self.save_config()
        with self.assertRaises(knowledge.Unavailable):
            knowledge.project(checkout / "src")

    def test_invalid_or_duplicate_identity(self):
        self.data["projects"][str(self.other)]["wing"] = "shop"
        self.save_config()
        with self.assertRaises(knowledge.Unavailable):
            knowledge.project(self.local)
        self.assertIsNone(hooks.wing_for(self.local))
        with self.assertRaises(knowledge.Unavailable):
            knowledge.project(self.repo("unknown/shop", "owner/shop"))
        with self.assertRaises(knowledge.Unavailable):
            knowledge.project(self.home)

    def test_foreign_git_pointer_and_insecure_config(self):
        fake = self.home / "unregistered"
        fake.mkdir()
        (fake / ".git").write_text(f"gitdir: {self.local}/.git\n")
        with self.assertRaisesRegex(knowledge.Unavailable, "Unregistered"):
            knowledge.project(fake)
        with self.assertRaises(knowledge.Unavailable):
            knowledge.project("")
        self.config.chmod(0o666)
        with self.assertRaisesRegex(knowledge.Unavailable, "permissions"):
            knowledge.project(self.local)

    def test_changed_remote_or_work_project_never_becomes_personal(self):
        for url in ["https://github.com.evil.example/team/mono", "git@github.com:someone/mono.git",
                    "https://user@github.com/team/mono", "file:///repo"]:
            git(self.team, "remote", "set-url", "origin", url)
            with self.assertRaises(knowledge.Unavailable):
                knowledge.project(self.team)
        git(self.team, "remote", "set-url", "origin", "https://github.com/team/mono.git")
        self.assertEqual(knowledge.project(self.team)["store"], "caddie")
        self.data["projects"][str(self.team)].update(store="personal", wing="work", capture=True)
        self.save_config()
        with self.assertRaises(knowledge.Unavailable):
            knowledge.project(self.team)
        self.assertIsNone(hooks.wing_for(self.team))

    def test_capture_is_independent_and_opt_in(self):
        self.assertIsNone(hooks.wing_for(self.local))
        self.assertIsNone(hooks.wing_for(self.team))
        self.assertIsNone(hooks.wing_for(None))
        self.assertIsNone(hooks.wing_for(self.home))
        self.data["projects"][str(self.local)]["capture"] = True
        self.save_config()
        self.assertEqual(hooks.wing_for(self.local), "shop")
        self.assertIsNone(hooks.wing_for(self.other))
        self.assertIsNone(hooks.wing_for(self.team))
        for event in ("session-start", "recall", "hook"):
            with patch.object(sys, "stdin", io.StringIO(json.dumps({"cwd": str(self.team)}))), \
                    patch.object(sys, "stdout", io.StringIO()) as out, patch.object(hooks, "run_capture") as capture:
                hooks.main(["hook.py", event, "stop"])
                self.assertEqual(json.loads(out.getvalue()), {})
                capture.assert_not_called()

    def test_call_scope_and_read_only_work(self):
        team = knowledge.project(self.team)
        local = knowledge.project(self.local)
        with patch.object(knowledge, "personal", return_value={"id": 1, "result": {}}) as private, \
                patch.object(knowledge, "caddie", return_value={"id": 1, "result": {}}) as remote:
            knowledge.call(local, knowledge.SEARCH, {"query": "test"})
            self.assertEqual(private.call_args.args[0]["params"]["arguments"],
                             {"query": "test", "wing": "shop", "limit": 3})
            knowledge.call(team, "caddie_graph_status", {})
            self.assertEqual(remote.call_args.args[1]["params"]["arguments"], {"repo": "mono"})
            for entry, name, args in [
                (local, knowledge.SEARCH, {"query": "test", "wing": "other_shop"}),
                (local, knowledge.SEARCH, {"query": "a" * 251}),
                (local, "caddie_graph_status", {}),
                (team, "caddie_graph_status", {"repo": "other"}),
                (team, knowledge.SAVE, {"content": "x", "room": "r"}),
                (team, "mempalace_delete_drawers", {}),
            ]:
                with self.assertRaises(knowledge.Unavailable):
                    knowledge.call(entry, name, args)
            self.assertEqual((private.call_count, remote.call_count), (1, 1))

    def test_personal_response_must_confirm_the_correct_wing(self):
        local = knowledge.project(self.local)
        def search(body):
            content = [{"type": "text", "text": json.dumps(body)}]
            reply = {"id": 1, "result": {"content": content}}
            with patch.object(knowledge, "execute", return_value=json.dumps(reply).encode()):
                return knowledge.call(local, knowledge.SEARCH, {"query": "issue"})
        good = {"filters": {"wing": "shop"}, "results": [{"wing": "shop"}]}
        self.assertIn("content", search(good))
        for bad in [dict(good, results=[{"wing": "other_shop"}]), dict(good, results=[{}]),
                    dict(good, filters={"wing": None}), {"error": "db unavailable"}]:
            with self.assertRaises(knowledge.Unavailable):
                search(bad)

    def test_guard_does_not_cross_profiles(self):
        local = dict(cwd=str(self.local), tool_name="mcp__mempalace__mempalace_search", tool_input={"wing": "shop"})
        team = dict(cwd=str(self.team), tool_name="mcp__caddie__mempalace_search", tool_input={})
        scoped = dict(local, tool_name="mcp__project-memory__mempalace_search",
                      tool_input={"query": "bug", "project": "owner/shop"})
        with patch.dict(os.environ, CLAUDE_PROJECT_DIR=str(self.local)):
            knowledge.guard(local, False)
            knowledge.guard(dict(local, tool_name="mcp__mempalace-2__mempalace_search"), False)
            knowledge.guard(scoped, False)
        graph = dict(team, tool_name="mcp__caddie__caddie_graph_status")
        with patch.dict(os.environ, CLAUDE_PROJECT_DIR=str(self.team)):
            knowledge.guard(team, True)
            knowledge.guard(graph, True)
            knowledge.guard(dict(graph, tool_input={"project": "team/mono"}), True)
            for name in ["mempalace_add_drawer", "mempalace_delete_drawers", "mempalace_mine"]:
                with self.assertRaises(knowledge.Unavailable):
                    knowledge.guard(dict(team, tool_name=f"mcp__caddie__{name}"), True)
        for data, work in [(local, True), (scoped, True), (dict(scoped, cwd=str(self.team)), False),
                           (dict(scoped, tool_input={**scoped["tool_input"], "wing": "shop"}), False),
                           (dict(graph, tool_input={"repo": "other"}), True), (dict(local, cwd=str(self.team)), False),
                           (dict(team, cwd=str(self.local)), False), (dict(local, tool_input={}), False),
                           (dict(local, tool_input={"wing": "other_shop"}), False)]:
            with patch.dict(os.environ, CLAUDE_PROJECT_DIR=data["cwd"]), self.assertRaises(knowledge.Unavailable):
                knowledge.guard(data, work)

    def test_changing_between_registered_projects_requires_a_new_mcp_session(self):
        save = dict(cwd=str(self.other), tool_name="mcp__project-memory__mempalace_add_drawer",
                    tool_input={"room": "test", "content": "fact", "project": "owner-two/shop"})
        with patch.dict(os.environ, CLAUDE_PROJECT_DIR=str(self.local)), self.assertRaises(knowledge.Unavailable):
            knowledge.guard(save, False)
        with patch.dict(os.environ, CLAUDE_PROJECT_DIR=""), self.assertRaises(knowledge.Unavailable):
            knowledge.guard(save, False)
        with patch.dict(os.environ, CLAUDE_PROJECT_DIR=str(self.other)):
            knowledge.guard(save, False)
        local = knowledge.project(self.local)
        for inputs in [save["tool_input"], {}, None]:
            with self.assertRaises(knowledge.Unavailable):
                knowledge.project_arguments(local, inputs)
        self.assertEqual(knowledge.project_arguments(local, {"project": "owner/shop", "query": "a"}),
                         {"query": "a"})

    def test_explicit_capture_cannot_ingest_an_extra_directory(self):
        backend = Mock()
        observed = []
        backend.run_hook.side_effect = lambda *_: observed.append(os.getenv("MEMPAL_DIR"))
        with patch.dict(os.environ, MEMPAL_DIR=str(self.other)), patch.object(sys, "stdin", io.StringIO()), \
                patch.object(hooks, "patch_capture", return_value=backend):
            hooks.run_capture("stop", "{}", {}, "shop")
        self.assertEqual(observed, [None])

    def test_rejects_mixed_or_malformed_transcripts(self):
        self.data["projects"][str(self.local)]["capture"] = True
        self.save_config()
        transcript = self.home / "sample.jsonl"
        def transcript_for(paths):
            transcript.write_text("".join(json.dumps({"cwd": str(path)}) + "\n" for path in paths))
            return hooks.same_project_transcript("shop", transcript)
        self.assertTrue(transcript_for([self.local, self.local]))
        self.assertFalse(transcript_for([self.local, self.team, self.local]))
        self.assertFalse(transcript_for([self.local, self.other]))
        self.assertFalse(transcript_for([]))
        transcript.write_text("{bad")
        self.assertFalse(hooks.same_project_transcript("shop", transcript))
        transcript.write_text(json.dumps({"cwd": str(self.local)}) + "\n[]\n")
        self.assertFalse(hooks.same_project_transcript("shop", transcript))

    def test_legacy_recall_excludes_other_wings_and_global_identity(self):
        layers = Mock()
        layers.Layer1.return_value.generate.return_value = "ESSENTIAL STORY for this project"
        searcher = Mock()
        searcher.search_memories.return_value = {"results": [
            {"wing": "other_shop", "text": "foreign", "similarity": 1},
            {"wing": "shop", "text": "local", "similarity": 1},
        ]}
        modules = {"mempalace.layers": layers, "mempalace.config": Mock(), "mempalace.searcher": searcher}
        with patch.dict(sys.modules, modules), patch.object(hooks, "emit") as emit, \
                patch.object(hooks, "run_capture"):
            hooks.session_start("", {}, "shop")
            layers.Layer1.assert_called_once_with(wing="shop")
            layers.MemoryStack.assert_not_called()
            hooks.recall({"prompt": "What happened with that recurring issue?"}, "shop")
            result = emit.call_args.args[1]
            self.assertIn("local", result)
            self.assertNotIn("foreign", result)

    def test_scanner_output_and_network_contract(self):
        team = knowledge.project(self.team)
        with patch.object(knowledge, "execute", return_value=b'{"decision":"deny"}') as execute, \
                patch.object(knowledge.http.client, "HTTPSConnection") as connect:
            with self.assertRaises(knowledge.Unavailable):
                knowledge.call(team, "caddie_graph_status", {})
            connect.assert_not_called()
            self.assertEqual(execute.call_count, 1)
        with patch.object(knowledge, "execute", side_effect=[b"", b'{"Authorization":"fake"}']), \
                patch.object(knowledge.http.client, "HTTPSConnection") as connect:
            response = connect.return_value.getresponse.return_value
            response.status = 200
            response.headers.get_content_type.return_value = "text/html"
            with self.assertRaisesRegex(knowledge.Unavailable, "response type"):
                knowledge.call(team, "caddie_graph_status", {})
            response.read.assert_not_called()

    def test_json_and_streaming_replies(self):
        message = {"jsonrpc": "2.0", "id": 1, "result": {"content": []}}
        data = json.dumps(message).encode()
        for mime, body in [("application/json", data), ("text/event-stream",
                           b': keepalive\n\ndata: {"method":"notifications/progress"}\n\ndata: ' + data + b"\n\n")]:
            response = io.BytesIO(body)
            response.headers = Message()
            response.headers["Content-Type"] = mime
            self.assertEqual(knowledge.response_message(response), message)

    def test_scanner_blocks_before_credentials_and_transport(self):
        team = knowledge.project(self.team)
        with patch.object(knowledge, "execute", side_effect=knowledge.Unavailable("blocked")) as execute, \
                patch.object(knowledge.http.client, "HTTPSConnection") as connect:
            with self.assertRaisesRegex(knowledge.Unavailable, "blocked"):
                knowledge.call(team, knowledge.SEARCH, {"query": "test"})
            self.assertEqual(execute.call_count, 1)
            self.assertEqual(execute.call_args.args[0][0].name, "caddie-scan")
            connect.assert_not_called()

    def rpc(self, path, binding):
        req = [{"method": "initialize", "id": 1, "params": {"protocolVersion": "2025-06-18"}},
               {"method": "notifications/initialized"}, {"method": "tools/list", "id": 2},
               {"method": "tools/call", "id": 3, "params": {"name": "mempalace_mine", "arguments": {}}}]
        result = subprocess.run([sys.executable, "-IB", ROOT / "bin/knowledge.py", "serve", "--root", binding],
                                cwd=path, input="".join(json.dumps(r) + "\n" for r in req),
                                text=True, capture_output=True, check=True, timeout=10)
        messages = [json.loads(line) for line in result.stdout.splitlines()]
        self.assertEqual([x["id"] for x in messages], [1, 2, 3])
        self.assertEqual(messages[0]["result"]["protocolVersion"], "2025-06-18")
        self.assertIn("error", messages[2])
        return messages[1]

    def test_live_stdio_discovery_no_network_or_helper(self):
        for path, names in [(self.team, set(knowledge.GRAPH) | {knowledge.SEARCH}),
                            (self.local, {knowledge.SEARCH, knowledge.SAVE})]:
            result = self.rpc(path, path)
            self.assertEqual({tool["name"] for tool in result["result"]["tools"]}, names)
            for tool in result["result"]["tools"]:
                self.assertIn("project", tool["inputSchema"]["required"])
        self.assertIn("error", self.rpc(self.team, self.local))
        self.assertIn("error", self.rpc(self.home, self.team))

    def test_server_forwards_only_matching_calls_without_the_project_selector(self):
        requests = []
        for i, project in enumerate(["owner/shop", "owner-two/shop", None]):
            args = {"room": "test", "content": "synthetic"}
            if project:
                args["project"] = project
            requests.append(json.dumps({"jsonrpc": "2.0", "id": i, "method": "tools/call",
                                        "params": {"name": knowledge.SAVE, "arguments": args}}))
        payload = json.dumps({"success": True, "wing": "shop"})
        result = {"content": [{"type": "text", "text": payload}]}
        with chdir(self.local), patch.object(sys, "stdin", io.StringIO("\n".join(requests))), \
                patch.object(sys, "stdout", io.StringIO()) as output, \
                patch.object(knowledge, "personal", return_value={"id": 1, "result": result}) as personal:
            knowledge.serve(str(self.local))
        replies = [json.loads(line) for line in output.getvalue().splitlines()]
        self.assertEqual(replies[0], {"jsonrpc": "2.0", "id": 0, "result": result})
        self.assertTrue(all("error" in reply for reply in replies[1:]))
        self.assertEqual(len(replies), 3)
        personal.assert_called_once()
        self.assertEqual(personal.call_args.args[0]["params"]["arguments"],
                         {"room": "test", "content": "synthetic", "wing": "shop"})


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
"""Cross-platform end-to-end test suite for pushover-cli (Unix, macOS, Windows)."""

import email.parser
import email.policy
import http.server
import os
import subprocess
import sys
import tempfile
import threading


def parse_multipart(content_type: str, body: bytes) -> dict:
    header = f"Content-Type: {content_type}\r\nMIME-Version: 1.0\r\n\r\n".encode("utf-8")
    msg = email.parser.BytesParser(policy=email.policy.default).parsebytes(header + body)
    fields = {}
    for part in msg.iter_parts():
        name = part.get_param("name", header="content-disposition")
        filename = part.get_filename()
        payload = part.get_payload(decode=True)
        if filename is not None:
            fields[name] = (filename, payload)
        else:
            fields[name] = payload.decode("utf-8", errors="replace")
    return fields


class MockPushover:
    def __init__(self):
        self.requests = []
        self.next_status = 200
        self.next_body = b'{"status":1,"request":"req-123"}'
        parent = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def do_POST(self):
                length = int(self.headers.get("Content-Length", 0))
                raw = self.rfile.read(length)
                ctype = self.headers.get("Content-Type", "")
                parent.requests.append(parse_multipart(ctype, raw))
                self.send_response(parent.next_status)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(parent.next_body)

            def log_message(self, *args):
                pass

        self.server = http.server.HTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}/1/messages.json"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()


def build_cmd(target_args: list[str], extra: list[str]) -> list[str]:
    return target_args + extra


def run_cli(target_args, extra, env_overrides=None, stdin_text=None):
    env = os.environ.copy()
    for k in list(env.keys()):
        if k.startswith("PUSHOVER_"):
            del env[k]
    if env_overrides:
        env.update(env_overrides)
    return subprocess.run(
        build_cmd(target_args, extra),
        env=env,
        input=stdin_text,
        capture_output=True,
        text=True,
    )


def main():
    args = sys.argv[1:]
    if not args:
        print("Usage: test_cli.py [--powershell] <path-to-pushover>", file=sys.stderr)
        sys.exit(2)

    if args[0] == "--powershell":
        target = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", args[1]]
    elif args[0] == "--exec":
        target = [args[1], args[2]]
    else:
        target = [args[0]]

    mock = MockPushover()
    tmpdir = tempfile.mkdtemp(prefix="pushover-cli-test-")
    try:
        base_env = {
            "PUSHOVER_API_URL": mock.url,
            "HOME": tmpdir,
            "USERPROFILE": tmpdir,
            "XDG_CONFIG_HOME": os.path.join(tmpdir, ".config"),
        }

        # 1. --help and --version
        r = run_cli(target, ["--help"], base_env)
        assert r.returncode == 0 and "Usage: pushover [options] <message>" in r.stdout, r

        r = run_cli(target, ["--version"], base_env)
        assert r.returncode == 0 and r.stdout.strip().startswith("pushover "), r

        # 2. Empty message / unknown option
        r = run_cli(target, [], base_env, stdin_text="")
        assert r.returncode == 1 and "Usage: pushover" in r.stderr and r.stdout == "", r

        r = run_cli(target, ["--nope", "hi"], base_env)
        assert r.returncode == 1 and "unknown option" in r.stderr, r

        # 3. Missing credentials shows fenced config template
        r = run_cli(target, ["hello"], base_env)
        assert r.returncode == 1 and "token = YOUR_APP_TOKEN" in r.stderr and "```" in r.stderr, r

        # 4. Explicit missing -f fails immediately
        r = run_cli(target, ["-f", os.path.join(tmpdir, "missing.conf"), "hello"], base_env)
        assert r.returncode == 1 and "cannot read config file" in r.stderr, r

        # 5. Config file parsing (CRLF, comments, uppercase/lowercase, quotes)
        cfg_path = os.path.join(tmpdir, "pushover.conf")
        with open(cfg_path, "wb") as f:
            f.write(
                b"# comment\r\n"
                b"\r\n"
                b'TOKEN = "cfg-token-123"\r\n'
                b"user = 'cfg-user-456'\r\n"
                b"title = Default Host\r\n"
                b"sound = bike\r\n"
                b"device = phone\r\n"
            )

        r = run_cli(target, ["-f", cfg_path, "Build finished"], base_env)
        assert r.returncode == 0 and r.stdout == "" and r.stderr == "", r
        req = mock.requests[-1]
        assert req["token"] == "cfg-token-123", req
        assert req["user"] == "cfg-user-456", req
        assert req["title"] == "Default Host", req
        assert req["sound"] == "bike", req
        assert req["device"] == "phone", req
        assert req["message"] == "Build finished", req

        # 6. Precedence: CLI > env > config
        env_override = dict(base_env)
        env_override["PUSHOVER_TITLE"] = "Env Title"
        env_override["PUSHOVER_SOUND"] = "cosmic"
        r = run_cli(
            target,
            ["-f", cfg_path, "--title=CLI Title", "-d", "dev1", "-d", "dev2", "Precedence test"],
            env_override,
        )
        assert r.returncode == 0, r
        req = mock.requests[-1]
        assert req["title"] == "CLI Title", req
        assert req["sound"] == "cosmic", req
        assert req["device"] == "dev1,dev2", req

        # 7. All optional Pushover fields + verbose output
        attach_path = os.path.join(tmpdir, "pic.bin")
        with open(attach_path, "wb") as f:
            f.write(b"\x89PNG\r\nTESTBYTES")

        r = run_cli(
            target,
            [
                "-T", "cli-tok",
                "-U", "cli-usr",
                "-p", "2",
                "-r", "60",
                "-e", "3600",
                "-c", "https://example.com/cb",
                "-u", "https://example.com",
                "-a", "Example",
                "-D", "1700000000",
                "--ttl", "300",
                "--html",
                "-A", attach_path,
                "-v",
                "<b>Alert</b>",
            ],
            base_env,
        )
        assert r.returncode == 0 and '"status":1' in r.stdout, r
        req = mock.requests[-1]
        assert req["token"] == "cli-tok", req
        assert req["user"] == "cli-usr", req
        assert req["priority"] == "2", req
        assert req["retry"] == "60", req
        assert req["expire"] == "3600", req
        assert req["callback"] == "https://example.com/cb", req
        assert req["url"] == "https://example.com", req
        assert req["url_title"] == "Example", req
        assert req["timestamp"] == "1700000000", req
        assert req["ttl"] == "300", req
        assert req["html"] == "1", req
        assert req["attachment"][1] == b"\x89PNG\r\nTESTBYTES", req

        # 8. Mutually exclusive --html and --monospace
        r = run_cli(target, ["-f", cfg_path, "--html", "--monospace", "hi"], base_env)
        assert r.returncode == 1 and "cannot be used together" in r.stderr, r

        # 9. Message from file, piped stdin, and conflict check
        msg_file = os.path.join(tmpdir, "msg.txt")
        with open(msg_file, "w", encoding="utf-8", newline="\n") as f:
            f.write("Line 1\nLine 2\n")

        r = run_cli(target, ["-f", cfg_path, "-m", msg_file], base_env)
        assert r.returncode == 0 and mock.requests[-1]["message"] == "Line 1\nLine 2", (r, mock.requests[-1])

        r = run_cli(target, ["-f", cfg_path, "-m", msg_file, "extra"], base_env)
        assert r.returncode == 1 and "cannot use both" in r.stderr, r

        r = run_cli(target, ["-f", cfg_path], base_env, stdin_text="Piped message\n")
        assert r.returncode == 0 and mock.requests[-1]["message"] == "Piped message", (r, mock.requests[-1])

        # 10. Security: leading @/< and shell metacharacters stay literal (no file upload, no eval)
        tricky = "@/etc/passwd <stdin $(echo PWNED) `echo PWNED` \"quotes\" 'single' a&b|c"
        r = run_cli(target, ["-f", cfg_path, "--", tricky], base_env)
        assert r.returncode == 0, r
        assert mock.requests[-1]["message"] == tricky, mock.requests[-1]

        # 11. End-of-options '--' allows messages starting with '-'
        r = run_cli(target, ["-f", cfg_path, "--", "-not-a-flag"], base_env)
        assert r.returncode == 0 and mock.requests[-1]["message"] == "-not-a-flag", (r, mock.requests[-1])

        # 12. HTTP 400 error propagation
        mock.next_status = 400
        mock.next_body = b'{"token":"invalid","errors":["application token is invalid"],"status":0}'
        r = run_cli(target, ["-f", cfg_path, "Should fail"], base_env)
        assert r.returncode == 1, r
        assert "HTTP 400" in r.stderr and "application token is invalid" in r.stderr, r
        assert r.stdout == "", r

        print("ALL 12 TEST GROUPS PASSED")
    finally:
        mock.close()
        for root, dirs, files in os.walk(tmpdir, topdown=False):
            for name in files:
                os.unlink(os.path.join(root, name))
            for name in dirs:
                os.rmdir(os.path.join(root, name))
        os.rmdir(tmpdir)


if __name__ == "__main__":
    main()

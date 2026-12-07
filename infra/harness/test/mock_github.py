"""Minimal GitHub REST mock for check-github.test.sh.

Serves only the endpoints scripts/check-github.sh calls. App endpoints require an
RS256 JWT that verifies against --public-key; repository endpoints require the
installation token this mock issued. Behaviour comes from a JSON scenario file:

  permissions           installation permissions object
  repository_selection  "selected" or "all"
  protected             what GET /repos/{o}/{r}/branches/main reports
  merge                 "reject" (405, approval required) or "allow" (200)
  merge_message         optional message for the 405 (default: the approving-review one)

Every request is appended to --log as "METHOD PATH". Pull request and branch
operations act on the bare git repository given by --git-dir.
"""

import argparse
import base64
import json
import re
import secrets
import subprocess
import tempfile
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

APP_ID = "12345"
INSTALLATION_ID = 777


def b64url_decode(part):
    return base64.urlsafe_b64decode(part + "=" * (-len(part) % 4))


class Handler(BaseHTTPRequestHandler):
    cfg = None
    token = "ghs_" + secrets.token_hex(16)
    pulls = {}

    def log_message(self, *args):
        pass

    def reply(self, status, body=None):
        data = b"" if status == 204 else json.dumps(body or {}).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def jwt_ok(self):
        auth = self.headers.get("Authorization", "")
        if not auth.startswith("Bearer "):
            return False
        parts = auth[len("Bearer "):].split(".")
        if len(parts) != 3:
            return False
        header = json.loads(b64url_decode(parts[0]))
        claims = json.loads(b64url_decode(parts[1]))
        now = time.time()
        if header.get("alg") != "RS256" or claims.get("iss") != APP_ID:
            return False
        if not (claims["iat"] <= now < claims["exp"]) or claims["exp"] - claims["iat"] > 600:
            return False
        with tempfile.NamedTemporaryFile() as sig:
            sig.write(b64url_decode(parts[2]))
            sig.flush()
            result = subprocess.run(
                ["openssl", "dgst", "-sha256", "-verify", self.cfg.public_key, "-signature", sig.name],
                input=f"{parts[0]}.{parts[1]}".encode(),
                capture_output=True,
            )
        return result.returncode == 0

    def token_ok(self):
        return self.headers.get("Authorization", "") == f"token {self.token}"

    def git(self, *args):
        return subprocess.run(["git", "--git-dir", self.cfg.git_dir, *args], capture_output=True, text=True)

    def body(self):
        length = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(length) or b"{}")

    def handle_any(self):
        with open(self.cfg.log, "a") as log:
            log.write(f"{self.command} {self.path}\n")
        scenario = json.load(open(self.cfg.scenario))
        method, path = self.command, self.path

        if method == "GET" and re.fullmatch(r"/repos/[^/]+/[^/]+/installation", path):
            if not self.jwt_ok():
                return self.reply(401, {"message": "A JSON web token could not be decoded"})
            return self.reply(200, {
                "id": INSTALLATION_ID,
                "app_slug": "harness-test",
                "repository_selection": scenario["repository_selection"],
                "permissions": scenario["permissions"],
                "events": [],
            })

        if method == "POST" and path == f"/app/installations/{INSTALLATION_ID}/access_tokens":
            if not self.jwt_ok():
                return self.reply(401, {"message": "A JSON web token could not be decoded"})
            repos = self.body().get("repositories", [])
            return self.reply(201, {
                "token": self.token,
                "expires_at": "2099-01-01T00:00:00Z",
                "permissions": scenario["permissions"],
                "repositories": [{"full_name": f"owner/{r}"} for r in repos],
            })

        if not self.token_ok():
            return self.reply(401, {"message": "Bad credentials"})

        if method == "GET" and re.fullmatch(r"/repos/[^/]+/[^/]+/branches/main", path):
            return self.reply(200, {"name": "main", "protected": scenario["protected"]})

        if method == "POST" and re.fullmatch(r"/repos/[^/]+/[^/]+/pulls", path):
            req = self.body()
            head = self.git("rev-parse", "--verify", f"refs/heads/{req['head']}")
            if head.returncode != 0 or req.get("draft"):
                return self.reply(422, {"message": "Validation Failed"})
            number = len(self.pulls) + 1
            self.pulls[number] = {"state": "open", "sha": head.stdout.strip()}
            return self.reply(201, {"number": number, "html_url": f"https://example.invalid/pull/{number}"})

        m = re.fullmatch(r"/repos/[^/]+/[^/]+/pulls/(\d+)/merge", path)
        if method == "PUT" and m:
            if scenario["merge"] == "reject":
                message = scenario.get(
                    "merge_message", "At least 1 approving review is required by reviewers with write access."
                )
                return self.reply(405, {"message": message})
            self.pulls[int(m.group(1))]["state"] = "merged"
            return self.reply(200, {"merged": True})

        m = re.fullmatch(r"/repos/[^/]+/[^/]+/pulls/(\d+)", path)
        if method == "PATCH" and m:
            self.pulls[int(m.group(1))]["state"] = self.body()["state"]
            return self.reply(200, {"state": self.pulls[int(m.group(1))]["state"]})

        m = re.fullmatch(r"/repos/[^/]+/[^/]+/git/refs/heads/(.+)", path)
        if method == "DELETE" and m:
            if self.git("update-ref", "-d", f"refs/heads/{m.group(1)}").returncode != 0:
                return self.reply(422, {"message": "Reference does not exist"})
            return self.reply(204)

        return self.reply(404, {"message": "Not Found"})

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = handle_any


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--scenario", required=True)
    parser.add_argument("--public-key", required=True)
    parser.add_argument("--git-dir", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--port-file", required=True)
    Handler.cfg = parser.parse_args()
    server = HTTPServer(("127.0.0.1", 0), Handler)
    with open(Handler.cfg.port_file, "w") as f:
        f.write(str(server.server_port))
    server.serve_forever()


if __name__ == "__main__":
    main()

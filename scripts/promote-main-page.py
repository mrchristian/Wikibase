#!/usr/bin/env python3
"""Copy the LOCAL Main Page wikitext to DEV, TEST or PROD (page only, no DB import).

    python scripts/promote-main-page.py --env dev              # dry run: shows a diff
    python scripts/promote-main-page.py --env dev --apply      # backs up the old text, then edits

The previous remote text is saved to backups/main-page-<env>-<timestamp>.txt before editing.
Credentials come from C:\\Wikibase\\.env (never printed): DEV_MW_ADMIN_PASS, NEWTEST_MW_ADMIN_PASS,
NEWPROD_MW_ADMIN_PASS, WEB_BASIC_AUTH_USER/PASS (DEV/TEST). Falls back to a prompt.
"""
import argparse
import difflib
import getpass
import os
import sys
import time
from pathlib import Path

import requests

ROOT = Path(__file__).resolve().parent.parent
LOCAL = "http://localhost:8080"
ENVS = {
    "dev": {"host": "https://dev-climatekg.tibwiki.io", "password_env": "DEV_MW_ADMIN_PASS", "basic": True},
    "test": {"host": "https://test-climatekg.tibwiki.io", "password_env": "NEWTEST_MW_ADMIN_PASS", "basic": True},
    "prod": {"host": "https://climatekg.tibwiki.io", "password_env": "NEWPROD_MW_ADMIN_PASS", "basic": False},
}


def env_value(name):
    if os.environ.get(name):
        return os.environ[name]
    path = ROOT / ".env"
    if path.exists():
        for line in path.read_text(encoding="utf-8").splitlines():
            if line.startswith(name + "="):
                return line.split("=", 1)[1].strip().strip("'\"")
    return None


def raw_text(session, host):
    r = session.get(host + "/w/index.php", params={"title": "Main_Page", "action": "raw"}, timeout=60)
    r.raise_for_status()
    return r.content.decode("utf-8")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--env", required=True, choices=list(ENVS))
    ap.add_argument("--apply", action="store_true")
    args = ap.parse_args()
    cfg = ENVS[args.env]
    api = cfg["host"] + "/w/api.php"

    session = requests.Session()
    if cfg["basic"]:
        user, pw = env_value("WEB_BASIC_AUTH_USER"), env_value("WEB_BASIC_AUTH_PASS")
        if user and pw:
            session.auth = (user, pw)

    local_text = raw_text(requests.Session(), LOCAL)
    remote_text = raw_text(session, cfg["host"])
    if local_text.strip() == remote_text.strip():
        print("[%s] Main Page already identical - nothing to do." % args.env)
        return

    diff = list(difflib.unified_diff(remote_text.splitlines(), local_text.splitlines(), "remote", "local", lineterm="", n=0))
    print("[%s] %d diff lines (remote %d chars -> local %d chars)" % (args.env, len(diff), len(remote_text), len(local_text)))
    for line in diff[:80]:
        print(line)
    if not args.apply:
        print("Dry run. Re-run with --apply to edit.")
        return

    backups = ROOT / "backups"
    backups.mkdir(exist_ok=True)
    backup = backups / ("main-page-%s-%s.txt" % (args.env, time.strftime("%Y%m%d_%H%M%S")))
    backup.write_text(remote_text, encoding="utf-8")
    print("Backup written: %s" % backup)

    password = env_value(cfg["password_env"]) or getpass.getpass("Password for %s admin: " % args.env)
    tok = session.get(api, params={"action": "query", "meta": "tokens", "type": "login", "format": "json"}, timeout=60).json()["query"]["tokens"]["logintoken"]
    lg = session.post(api, data={"action": "login", "lgname": "admin", "lgpassword": password, "lgtoken": tok, "format": "json"}, timeout=60).json()
    if lg.get("login", {}).get("result") != "Success":
        sys.exit("Login failed: %s" % lg.get("login", {}).get("reason", lg))
    csrf = session.get(api, params={"action": "query", "meta": "tokens", "format": "json"}, timeout=60).json()["query"]["tokens"]["csrftoken"]
    res = session.post(api, data={"action": "edit", "title": "Main Page", "text": local_text, "summary": "Promote Main Page from LOCAL (reports table: full titles + acronyms)", "token": csrf, "format": "json"}, timeout=120).json()
    print(res)
    if res.get("edit", {}).get("result") != "Success":
        sys.exit(1)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""
Put the dashboard count panels (Reports, Chapters, Authors, Glossary terms, Acronyms)
on the Main Page of one environment.

The panels are plain wikitext (docs/dashboard-panels.wikitext). The numbers are filled
in in the browser by resources/dashboard/ckg-dashboard.js, which MediaWiki loads on the
Main Page only (LocalSettings.dashboard.php). So this script only has to place the
markup; it never needs to know any counts.

    python scripts/apply-dashboard-panels.py --env local            # dry run
    python scripts/apply-dashboard-panels.py --env local --apply    # edit Main_Page

The block sits between <!-- ckg-dashboard:start --> and <!-- ckg-dashboard:end -->.
A re-run replaces only that block. The rest of the Main Page is never touched. A new
block is inserted as the SECOND row: after the intro row (heading + AR6 graph) and before
<div class="climatekg-home-grid"> (the three cards). If that grid is not found it goes at the
top of the page, after __NOTOC__ if there is one.

Credentials come from C:\\Wikibase\\.env (never printed): WB_PASSWORD, DEV_MW_ADMIN_PASS,
TEST_MW_ADMIN_PASS, PROD_MW_ADMIN_PASS; WEB_BASIC_AUTH_USER/PASS for DEV/TEST.
"""

import argparse
import getpass
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PANELS = ROOT / "docs" / "dashboard-panels.wikitext"
PAGE = "Main_Page"
START = "<!-- ckg-dashboard:start -->"
END = "<!-- ckg-dashboard:end -->"
GRID = '<div class="climatekg-home-grid">'

ENVS = {
    "local": {"host": "http://localhost:8080", "label": "LOCAL", "password_env": "WB_PASSWORD", "basic": False},
    "dev": {"host": "https://dev-climatekg.tibwiki.io", "label": "DEV", "password_env": "DEV_MW_ADMIN_PASS", "basic": True},
    "test": {"host": "https://test-climatekg.tibwiki.io", "label": "TEST", "password_env": "TEST_MW_ADMIN_PASS", "basic": True},
    "prod": {"host": "https://climatekg.tibwiki.io", "label": "PROD", "password_env": "PROD_MW_ADMIN_PASS", "basic": False},
}


def env_value(name):
    if os.environ.get(name):
        return os.environ[name]
    path = ROOT / ".env"
    if path.is_file():
        for line in path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line.startswith("#") or "=" not in line:
                continue
            key, _, value = line.partition("=")
            if key.strip() == name and value.strip():
                return value.strip()
    return None


def merge(current, block):
    """Return the Main Page text with the dashboard block inserted or replaced."""
    block = block.strip("\n") + "\n"
    had_block = START in current and END in current
    if had_block:
        # Take the old block out first, then insert the new one in the canonical place, so
        # the spacing is the same on every run.
        pattern = re.compile(re.escape(START) + r".*?" + re.escape(END) + r"[ \t]*\n?", re.S)
        current = pattern.sub("", current)
    grid = current.find(GRID)
    if grid != -1:
        new = current[:grid].rstrip("\n") + "\n\n" + block + "\n" + current[grid:]
        where = "as the second row (before the card grid)"
        return new, ("replace the existing dashboard block " if had_block else "insert the block ") + where
    m = re.match(r"\s*__NOTOC__[ \t]*\n", current)
    if m:
        # No blank line between __NOTOC__ and the block: a blank line plus the HTML comment
        # would render as an empty paragraph above the panels.
        new = current[: m.end()] + block + "\n" + current[m.end():].lstrip("\n")
        where = "after __NOTOC__"
    else:
        new = block + "\n" + current.lstrip("\n")
        where = "at the top"
    return new, ("replace the existing dashboard block " if had_block else "insert the block ") + where


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--env", required=True, choices=list(ENVS))
    ap.add_argument("--apply", action="store_true", help="really edit the wiki (default is a dry run)")
    args = ap.parse_args()

    import requests

    cfg = ENVS[args.env]
    api = cfg["host"] + "/w/api.php"
    session = requests.Session()
    if cfg["basic"]:
        user, pw = env_value("WEB_BASIC_AUTH_USER"), env_value("WEB_BASIC_AUTH_PASS")
        if user and pw:
            session.auth = (user, pw)
        else:
            print("[warn] %s is behind Basic Auth but WEB_BASIC_AUTH_USER/PASS are not set" % cfg["label"])

    r = session.get(api, params={"action": "query", "prop": "revisions", "titles": PAGE, "rvprop": "content",
                                 "rvslots": "main", "format": "json"}, timeout=60)
    r.raise_for_status()
    page = next(iter(r.json()["query"]["pages"].values()))
    if "missing" in page:
        sys.exit("[error] %s does not exist on %s" % (PAGE, cfg["label"]))
    current = page["revisions"][0]["slots"]["main"]["*"].replace("\r\n", "\n")
    block = PANELS.read_text(encoding="utf-8").replace("\r\n", "\n")
    new, action = merge(current, block)
    print("[info] %s: would %s (page %d -> %d chars)" % (cfg["label"], action, len(current), len(new)))

    if new.rstrip() == current.rstrip():
        print("[ok] Main Page already up to date, nothing to do")
        return
    if not args.apply:
        print("[dry-run] nothing written. Re-run with --apply to edit %s." % api)
        return

    password = env_value(cfg["password_env"]) or getpass.getpass("Enter password for %s: " % cfg["password_env"])
    tok = session.get(api, params={"action": "query", "meta": "tokens", "type": "login", "format": "json"}, timeout=60)
    tok.raise_for_status()
    lg = session.post(api, data={"action": "login", "lgname": "admin", "lgpassword": password,
                                 "lgtoken": tok.json()["query"]["tokens"]["logintoken"], "format": "json"}, timeout=60)
    lg.raise_for_status()
    if lg.json().get("login", {}).get("result") != "Success":
        sys.exit("[error] login failed: %s" % lg.json().get("login", {}).get("result"))
    csrf = session.get(api, params={"action": "query", "meta": "tokens", "format": "json"}, timeout=60).json()["query"]["tokens"]["csrftoken"]
    ed = session.post(api, data={"action": "edit", "title": PAGE, "text": new, "token": csrf, "format": "json",
                                 "summary": "Add/update dashboard count panels (scripts/apply-dashboard-panels.py)"}, timeout=120)
    ed.raise_for_status()
    res = ed.json()
    if res.get("edit", {}).get("result") != "Success":
        sys.exit("[error] edit failed: %s" % res)
    print("[ok] edited %s on %s (revision %s)" % (PAGE, cfg["label"], res["edit"].get("newrevid", "unchanged")))


if __name__ == "__main__":
    main()

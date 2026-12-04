#!/usr/bin/env python3
"""
Per-environment versions of the chapter-context SPARQL query, and publishing
them as an example in the Query UI "Examples" button.

The master query is docs/sparql/chapter-context.rq (PROD host). Concept URIs
differ per environment, so the ONLY difference between the environments is the
host in the PREFIX lines. This script generates the variants from the master so
they cannot drift apart:

    python scripts/sparql-env-queries.py --write-files
        writes docs/sparql/chapter-context.{local,dev,test,prod}.rq

    python scripts/sparql-env-queries.py --publish --env local            # dry run
    python scripts/sparql-env-queries.py --publish --env local --apply    # edit the wiki page

--publish adds (or replaces) one section in the wiki page "Project:SPARQL/examples"
of that environment. The Query UI "Examples" button reads that page: every
"=== heading ===" followed by a <syntaxhighlight> block becomes one example.
The section is wrapped in <!-- chapter-context:start/end --> markers, so
re-running replaces only that section and never touches the other examples.
If the page does not exist yet it is created from docs/project-sparql-examples.wikitext.

Credentials come from C:\\Wikibase\\.env (never printed):
    WB_PASSWORD, DEV_MW_ADMIN_PASS, TEST_MW_ADMIN_PASS, PROD_MW_ADMIN_PASS
    WEB_BASIC_AUTH_USER / WEB_BASIC_AUTH_PASS   (DEV/TEST host-level Basic Auth)
"""

import argparse
import getpass
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
MASTER = DOCS / "sparql" / "chapter-context.rq"
BASE_PAGE = DOCS / "project-sparql-examples.wikitext"
MASTER_HOST = "https://climatekg.tibwiki.io"
EXAMPLES_PAGE = "Project:SPARQL/examples"
MARK_START = "<!-- chapter-context:start -->"
MARK_END = "<!-- chapter-context:end -->"

ENVS = {
    "local": {"host": "http://localhost:8080", "label": "LOCAL", "password_env": "WB_PASSWORD", "basic": False},
    "dev":   {"host": "https://dev-climatekg.tibwiki.io", "label": "DEV", "password_env": "DEV_MW_ADMIN_PASS", "basic": True},
    "test":  {"host": "https://test-climatekg.tibwiki.io", "label": "TEST", "password_env": "TEST_MW_ADMIN_PASS", "basic": True},
    "prod":  {"host": MASTER_HOST, "label": "PROD", "password_env": "PROD_MW_ADMIN_PASS", "basic": False},
}


def env_value(name):
    """Value from the process environment or C:\\Wikibase\\.env, else None."""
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


def read_master():
    return MASTER.read_text(encoding="utf-8").replace("\r\n", "\n")


def variant(env):
    """Master query with the host swapped and the header comment adjusted."""
    cfg = ENVS[env]
    text = read_master().replace(MASTER_HOST, cfg["host"])
    note = ("# Environment: %s (host %s). Generated from chapter-context.rq by "
            "scripts/sparql-env-queries.py; edit the master, not this file." % (cfg["label"], cfg["host"]))
    text, n = re.subn(r"(?m)^# Other environment:.*$", note, text)
    if n != 1:
        sys.exit("[error] master query has no '# Other environment:' header line to replace")
    return text


def example_text(env):
    """Short form for the Examples page: comments dropped (the proxy rejects very long URLs)."""
    keep = []
    for line in variant(env).splitlines():
        if line.lstrip().startswith("#") and not line.startswith("#defaultView"):
            continue
        keep.append(line)
    hint = "# Chapter: change the id (Q127 = Asia) in all 3 VALUES lines. Other chapters: see the docs."
    keep.insert(1, hint)
    return "\n".join(keep).strip() + "\n"


def section(env):
    return (
        MARK_START + "\n"
        "== Chapter context ==\n\n"
        "=== One chapter in context: Asia (hierarchy, authors, bibliography, acronyms, glossary) ===\n"
        '<syntaxhighlight lang="sparql">\n'
        + example_text(env) +
        "</syntaxhighlight>\n"
        + MARK_END + "\n"
    )


def write_files():
    for env in ENVS:
        out = DOCS / "sparql" / ("chapter-context.%s.rq" % env)
        out.write_text(variant(env), encoding="utf-8", newline="\n")
        print("[ok] wrote %s (%d chars)" % (out.relative_to(ROOT), len(variant(env))))


def publish(env, apply):
    import requests

    cfg = ENVS[env]
    api = cfg["host"] + "/w/api.php"
    session = requests.Session()
    if cfg["basic"]:
        user, pw = env_value("WEB_BASIC_AUTH_USER"), env_value("WEB_BASIC_AUTH_PASS")
        if user and pw:
            session.auth = (user, pw)
            print("[info] Basic Auth: enabled")
        else:
            print("[warn] %s is behind Basic Auth but WEB_BASIC_AUTH_USER/PASS are not set" % cfg["label"])

    r = session.get(api, params={"action": "query", "prop": "revisions", "titles": EXAMPLES_PAGE,
                                 "rvprop": "content", "rvslots": "main", "format": "json"}, timeout=60)
    r.raise_for_status()
    page = next(iter(r.json()["query"]["pages"].values()))
    exists = "missing" not in page
    if exists:
        current = page["revisions"][0]["slots"]["main"]["*"].replace("\r\n", "\n")
        print("[info] page exists on %s (%d chars)" % (cfg["label"], len(current)))
    else:
        current = BASE_PAGE.read_text(encoding="utf-8").replace("\r\n", "\n")
        print("[info] page missing on %s: would be created from %s" % (cfg["label"], BASE_PAGE.name))

    new_section = section(env)
    if MARK_START in current and MARK_END in current:
        pattern = re.compile(re.escape(MARK_START) + r".*?" + re.escape(MARK_END) + r"\n?", re.S)
        new = pattern.sub(lambda m: new_section, current)
        action = "replace the existing chapter-context section"
    else:
        new = current.rstrip("\n") + "\n\n" + new_section
        action = "append the chapter-context section"
    print("[info] would %s (page %d -> %d chars, section %d chars)" % (action, len(current), len(new), len(new_section)))

    # MediaWiki strips trailing whitespace on save, so compare without it.
    if new.rstrip() == current.rstrip():
        print("[ok] page already up to date, nothing to do")
        return
    if not apply:
        print("[dry-run] nothing written. Re-run with --apply to edit %s." % api)
        return

    password = env_value(cfg["password_env"])
    if not password:
        print("[warn] %s not found in environment or .env" % cfg["password_env"])
        password = getpass.getpass("Enter password for %s: " % cfg["password_env"])
    tok = session.get(api, params={"action": "query", "meta": "tokens", "type": "login", "format": "json"}, timeout=60)
    tok.raise_for_status()
    lg = session.post(api, data={"action": "login", "lgname": "admin", "lgpassword": password,
                                 "lgtoken": tok.json()["query"]["tokens"]["logintoken"], "format": "json"}, timeout=60)
    lg.raise_for_status()
    result = lg.json().get("login", {}).get("result")
    if result != "Success":
        sys.exit("[error] login failed: %s" % result)
    csrf = session.get(api, params={"action": "query", "meta": "tokens", "format": "json"}, timeout=60).json()["query"]["tokens"]["csrftoken"]
    ed = session.post(api, data={"action": "edit", "title": EXAMPLES_PAGE, "text": new, "token": csrf,
                                 "summary": "Add/update chapter-context example (scripts/sparql-env-queries.py)",
                                 "format": "json"}, timeout=120)
    ed.raise_for_status()
    res = ed.json()
    if res.get("edit", {}).get("result") != "Success":
        sys.exit("[error] edit failed: %s" % res)
    print("[ok] edited %s on %s (new revision %s)" % (EXAMPLES_PAGE, cfg["label"], res["edit"].get("newrevid", "none: unchanged")))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--write-files", action="store_true", help="write docs/sparql/chapter-context.<env>.rq")
    ap.add_argument("--publish", action="store_true", help="add the query to the env's Examples page")
    ap.add_argument("--env", choices=list(ENVS), help="environment for --publish")
    ap.add_argument("--apply", action="store_true", help="really edit the wiki (default is a dry run)")
    args = ap.parse_args()
    if not (args.write_files or args.publish):
        ap.error("give --write-files and/or --publish")
    if args.write_files:
        write_files()
    if args.publish:
        if not args.env:
            ap.error("--publish needs --env")
        publish(args.env, args.apply)


if __name__ == "__main__":
    main()

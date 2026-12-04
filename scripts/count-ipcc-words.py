#!/usr/bin/env python3
"""
Count the words of all pages in the IPCC namespace and store the number for the
home page dashboard ("IPCC words" panel).

Why a script and not live in the browser: the 99 pages hold about 61 MB of wikitext
(roughly 8 million words). Reading and counting that on every page view is impossible,
so the number is computed here and saved as the text of one small wiki page,
MediaWiki:Ckg-ipcc-words, in the form  <words>|<YYYY-MM-DD>|<pages>.
The dashboard script reads that page.

What is counted (the same rule on every environment):
  * every page of the IPCC namespace (id 3000), redirects excluded
  * the RENDERED page, i.e. what a reader sees (templates expanded), not the wikitext
  * text only: scripts, styles, citation markers like [12] and edit links are dropped
  * a word is a run of non-space characters that contains at least one letter or digit,
    so lone dashes, bullets and "|" are not words

    python scripts/count-ipcc-words.py --env local            # count and print, write nothing
    python scripts/count-ipcc-words.py --env local --apply    # also store the number in the wiki

A page that cannot be rendered stops the run: a partial number is never written.
Re-run after the IPCC pages change (an import or an edit). A re-run on unchanged content
gives the same number.

Credentials (only for --apply) come from C:\\Wikibase\\.env, never printed:
WB_PASSWORD, DEV_MW_ADMIN_PASS, TEST_MW_ADMIN_PASS, PROD_MW_ADMIN_PASS;
WEB_BASIC_AUTH_USER / WEB_BASIC_AUTH_PASS for DEV/TEST (reading needs them too).
"""

import argparse
import getpass
import os
import re
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import date
from html.parser import HTMLParser
from pathlib import Path

import requests

ROOT = Path(__file__).resolve().parent.parent
NAMESPACE = 3000
STORE_PAGE = "MediaWiki:Ckg-ipcc-words"
WORKERS = 4

ENVS = {
    "local": {"host": "http://localhost:8080", "label": "LOCAL", "password_env": "WB_PASSWORD", "basic": False},
    "dev": {"host": "https://dev-climatekg.tibwiki.io", "label": "DEV", "password_env": "DEV_MW_ADMIN_PASS", "basic": True},
    "test": {"host": "https://test-climatekg.tibwiki.io", "label": "TEST", "password_env": "TEST_MW_ADMIN_PASS", "basic": True},
    "prod": {"host": "https://climatekg.tibwiki.io", "label": "PROD", "password_env": "PROD_MW_ADMIN_PASS", "basic": False},
}

VOID = {"br", "img", "hr", "input", "meta", "link", "wbr", "area", "col", "source", "track", "embed", "param", "base"}
# A space is inserted at these tags so that "</td><td>" or "</p><p>" never glue two words together.
BLOCK = {"p", "div", "li", "ul", "ol", "dl", "dt", "dd", "tr", "td", "th", "table", "caption", "br", "hr",
         "h1", "h2", "h3", "h4", "h5", "h6", "section", "blockquote", "pre", "figure", "figcaption"}


class VisibleText(HTMLParser):
    """Collects the text a reader sees. Skips scripts, styles, citation markers, edit links, hidden blocks."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts = []
        self.stack = []
        self.skipping = 0

    def handle_starttag(self, tag, attrs):
        if tag in BLOCK:
            self.parts.append(" ")
        if tag in VOID:
            return
        a = dict(attrs)
        classes = (a.get("class") or "").split()
        style = (a.get("style") or "").replace(" ", "").lower()
        skip = (tag in ("script", "style")
                or (tag == "sup" and "reference" in classes)
                or "mw-editsection" in classes
                or "display:none" in style)
        self.stack.append(skip)
        if skip:
            self.skipping += 1

    def handle_endtag(self, tag):
        if tag in BLOCK:
            self.parts.append(" ")
        if tag in VOID:
            return
        if self.stack and self.stack.pop():
            self.skipping -= 1

    def handle_data(self, data):
        if not self.skipping:
            self.parts.append(data)


def count_words(html):
    parser = VisibleText()
    parser.feed(html)
    parser.close()
    text = "".join(parser.parts)
    return sum(1 for token in text.split() if re.search(r"\w", token))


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


def make_session(cfg):
    s = requests.Session()
    if cfg["basic"]:
        user, pw = env_value("WEB_BASIC_AUTH_USER"), env_value("WEB_BASIC_AUTH_PASS")
        if user and pw:
            s.auth = (user, pw)
        else:
            print("[warn] %s is behind Basic Auth but WEB_BASIC_AUTH_USER/PASS are not set" % cfg["label"])
    return s


def list_pages(session, api):
    titles, cont = [], {}
    while True:
        params = {"action": "query", "list": "allpages", "apnamespace": NAMESPACE, "apfilterredir": "nonredirects",
                  "aplimit": "max", "format": "json", "formatversion": 2}
        params.update(cont)
        r = session.get(api, params=params, timeout=60)
        r.raise_for_status()
        data = r.json()
        titles += [p["title"] for p in data["query"]["allpages"]]
        if "continue" not in data:
            return titles
        cont = data["continue"]


def page_words(cfg, api, title, retries=3):
    last = None
    for attempt in range(retries):
        try:
            session = make_session(cfg)
            r = session.get(api, params={"action": "parse", "page": title, "prop": "text", "disablelimitreport": 1,
                                         "disableeditsection": 1, "disabletoc": 1, "format": "json",
                                         "formatversion": 2}, timeout=300)
            r.raise_for_status()
            data = r.json()
            if "error" in data:
                raise RuntimeError(data["error"].get("info", "api error"))
            return count_words(data["parse"]["text"])
        except Exception as exc:  # retried, then reported
            last = exc
            time.sleep(2 * (attempt + 1))
    raise RuntimeError("%s: %s" % (title, last))


def store(cfg, api, value):
    session = make_session(cfg)
    password = env_value(cfg["password_env"]) or getpass.getpass("Enter password for %s: " % cfg["password_env"])
    tok = session.get(api, params={"action": "query", "meta": "tokens", "type": "login", "format": "json"}, timeout=60)
    tok.raise_for_status()
    lg = session.post(api, data={"action": "login", "lgname": "admin", "lgpassword": password,
                                 "lgtoken": tok.json()["query"]["tokens"]["logintoken"], "format": "json"}, timeout=60)
    lg.raise_for_status()
    if lg.json().get("login", {}).get("result") != "Success":
        sys.exit("[error] login failed: %s" % lg.json().get("login", {}).get("result"))
    csrf = session.get(api, params={"action": "query", "meta": "tokens", "format": "json"}, timeout=60).json()["query"]["tokens"]["csrftoken"]
    ed = session.post(api, data={"action": "edit", "title": STORE_PAGE, "text": value, "token": csrf, "format": "json",
                                 "summary": "IPCC word count for the home page dashboard (scripts/count-ipcc-words.py)"}, timeout=120)
    ed.raise_for_status()
    res = ed.json()
    if res.get("edit", {}).get("result") != "Success":
        sys.exit("[error] edit failed: %s" % res)
    return res["edit"].get("newrevid", "unchanged")


def stored_value(cfg, api):
    session = make_session(cfg)
    r = session.get(api, params={"action": "query", "prop": "revisions", "titles": STORE_PAGE, "rvprop": "content",
                                 "rvslots": "main", "format": "json", "formatversion": 2}, timeout=60)
    r.raise_for_status()
    page = r.json()["query"]["pages"][0]
    if page.get("missing") or "revisions" not in page:
        return None
    return page["revisions"][0]["slots"]["main"]["content"].strip()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--env", required=True, choices=list(ENVS))
    ap.add_argument("--apply", action="store_true", help="store the number in %s (default: print only)" % STORE_PAGE)
    args = ap.parse_args()

    cfg = ENVS[args.env]
    api = cfg["host"] + "/w/api.php"
    started = time.time()
    titles = list_pages(make_session(cfg), api)
    print("[info] %s: %d pages in namespace %d (redirects excluded)" % (cfg["label"], len(titles), NAMESPACE))
    if not titles:
        sys.exit("[error] no pages found, nothing to count")

    counts = {}
    with ThreadPoolExecutor(max_workers=WORKERS) as pool:
        futures = {pool.submit(page_words, cfg, api, t): t for t in titles}
        for i, fut in enumerate(as_completed(futures), 1):
            counts[futures[fut]] = fut.result()  # raises on a failed page: no partial total
            if i % 20 == 0 or i == len(titles):
                print("[info] counted %d / %d pages (%ds)" % (i, len(titles), time.time() - started))

    total = sum(counts.values())
    value = "%d|%s|%d" % (total, date.today().isoformat(), len(titles))
    print("[ok] total: %s words in %d pages (average %d per page, %ds)" % (format(total, ","), len(titles), total // len(titles), time.time() - started))
    print("     largest: " + "; ".join("%s %s" % (t.replace("IPCC:", ""), format(n, ",")) for t, n in sorted(counts.items(), key=lambda kv: -kv[1])[:4]))
    print("     smallest: " + "; ".join("%s %s" % (t.replace("IPCC:", ""), format(n, ",")) for t, n in sorted(counts.items(), key=lambda kv: kv[1])[:3]))

    current = stored_value(cfg, api)
    print("[info] stored now in %s: %s" % (STORE_PAGE, current or "(page does not exist)"))
    print("[info] value to store: %s" % value)
    if not args.apply:
        print("[dry-run] nothing written. Re-run with --apply to store it on %s." % cfg["label"])
        return
    print("[ok] stored in %s on %s (revision %s)" % (STORE_PAGE, cfg["label"], store(cfg, api, value)))


if __name__ == "__main__":
    main()

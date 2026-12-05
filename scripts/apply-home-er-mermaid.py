"""Insert/replace the native Mermaid ER block (docs/home-er-mermaid.wikitext) on the LOCAL Main Page,
just before <!-- home-er:end -->."""
import os
import re
import sys

import requests

API = "http://localhost:8080/w/api.php"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def env(key):
    with open(os.path.join(ROOT, ".env"), encoding="utf-8") as f:
        for line in f:
            if line.startswith(key + "="):
                return line.split("=", 1)[1].strip()
    sys.exit("missing " + key)


s = requests.Session()
tok = s.get(API, params={"action": "query", "meta": "tokens", "type": "login", "format": "json"}).json()["query"]["tokens"]["logintoken"]
r = s.post(API, data={"action": "login", "lgname": "admin", "lgpassword": env("WB_PASSWORD"), "lgtoken": tok, "format": "json"}).json()
assert r["login"]["result"] == "Success", r
csrf = s.get(API, params={"action": "query", "meta": "tokens", "format": "json"}).json()["query"]["tokens"]["csrftoken"]

text = s.get(API, params={"action": "query", "prop": "revisions", "rvprop": "content", "rvslots": "main", "titles": "Main Page", "format": "json", "formatversion": 2}).json()["query"]["pages"][0]["revisions"][0]["slots"]["main"]["content"]
with open(os.path.join(ROOT, "docs", "home-er-mermaid.wikitext"), encoding="utf-8") as f:
    block = f.read().strip()

text = re.sub(r"\n?<!-- home-er-mermaid:start -->.*?<!-- home-er-mermaid:end -->", "", text, flags=re.S)
new, n = re.subn(r"(<!-- home-er:end -->)", lambda m: block + "\n" + m.group(1), text, count=1)
if n != 1:
    sys.exit("home-er:end marker not found in Main Page")
res = s.post(API, data={"action": "edit", "title": "Main Page", "text": new, "summary": "Scientists card: native Mermaid ER diagram (experiment)", "token": csrf, "format": "json"}).json()
print(res)

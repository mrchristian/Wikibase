"""Replace the reports table on the LOCAL Main Page with docs/home-policymakers-reports.wikitext."""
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
with open(os.path.join(ROOT, "docs", "home-policymakers-reports.wikitext"), encoding="utf-8") as f:
    table = f.read().strip()

new, n = re.subn(r"(<!-- home-reports:start -->).*?(<!-- home-reports:end -->)", lambda m: m.group(1) + "\n" + table + "\n" + m.group(2), text, flags=re.S)
if n != 1:
    sys.exit("markers not found in Main Page")
res = s.post(API, data={"action": "edit", "title": "Main Page", "text": new, "summary": "Reports table: full titles", "token": csrf, "format": "json"}).json()
print(res)

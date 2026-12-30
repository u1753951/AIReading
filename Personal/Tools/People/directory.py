"""Review changes as data, never import code or download a directory at runtime."""
import argparse
import datetime as dt
import json
import os
import pathlib
import re
import tempfile
import urllib.parse as uri

ROOT = pathlib.Path(__file__).resolve().parents[2]
LIVE = ROOT / "AIReading/People/AuthorDirectory.json"
RESERVED = {"x":"x.com","weibo":"weibo.com","facebook":"www.facebook.com","red":"www.xiaohongshu.com"}


def check(test, note):
    if not test:
        raise ValueError(note)


def url(s, query=False):
    u = uri.urlsplit(s)
    check(u.scheme == "https" and u.hostname == u.netloc and "." in u.hostname and not u.fragment and
          (query or not u.query) and "\\" not in s and "\n" not in s, "URL disallowed")
    return u


def validate(doc):
    check(doc["schema"] == 1 and type(doc["version"]) is int and doc["version"] > 0, "unknown schema/version")
    dt.date.fromisoformat(doc["reviewed"])
    check(len(doc["authors"]) <= 300, "review size")
    authors, pages, feeds, handles = set(), set(), set(), set()
    for person in doc["authors"]:
        key = person["id"]
        check(re.fullmatch("[a-z0-9-]{2,64}",key) and key not in authors, "duplicate or invalid ID " + key)
        check(all(person[k].strip() for k in ["name","role","alias"]) and person["sources"], "missing attribution " + key)
        authors.add(key)
        url(person["evidence"], True)
        ordered = set()
        for s in person["sources"]:
            platform = s["kind"]
            p = url(s["page"])
            url(s["proof"],True)
            check(platform in {*RESERVED,"site","mirror","mastodon","blog","essays"} and platform not in ordered and
                  s["page"] not in pages, "duplicate or unknown source " + key)
            check(RESERVED.get(platform,p.hostname) == p.hostname, "wrong platform host")
            ordered.add(platform)
            pages.add(s["page"])
            if "feed" not in s:
                check(platform in {*RESERVED,"site"}, "missing feed")
                continue
            f = url(s["feed"], platform == "mastodon")
            check(s["feed"] not in feeds, "duplicate feed")
            feeds.add(s["feed"])
            if platform in RESERVED:
                check(bool(s.get("grant")) and bool(s.get("account")), "private authorization must be recorded")
                check(re.fullmatch("[a-f0-9]{24}" if platform=="red" else "[0-9]+",s["account"]),"pin platform ID")
            else:
                check(f.hostname == p.hostname and platform != "site", "feed not bound to publication")
                if platform == "mirror":
                    handle = p.path[1:]
                    check(re.fullmatch("[A-Za-z0-9_]{1,15}",handle) and handle.lower() not in handles, "invalid mirror handle")
                    check(handle.lower() not in {"search","i","explore","login","settings","home"}, "reserved route")
                    handles.add(handle.lower())
                    check(p.hostname=="nitter.gq" and s["feed"] == s["page"]+"/rss" and
                          s["title"].endswith(" / @"+handle) and "account" not in s and "grant" not in s, "wrong mirror binding")
                    check(any(x["kind"]=="x" and x["page"]=="https://x.com/"+handle for x in person["sources"]), "no matching X identity")
                elif platform == "mastodon":
                    check(re.fullmatch("[0-9]+",s["account"]) and p.path.startswith("/@") and
                          f.path == "/api/v1/accounts/"+s["account"]+"/statuses", "unbound account")
                    check(f.query=="limit=40&exclude_replies=true&exclude_reblogs=true","unexpected arguments")
                else:
                    check(s["pattern"].startswith("^/") and s["pattern"].endswith("$"), "anchor source links")
                    re.compile(s["pattern"])
                    if platform == "essays":
                        check(f.hostname=="darioamodei.com" and f.path=="/sitemap.xml","unsupported sitemap")
                    else:
                        check(bool(s["title"]), "pin title")
    print(f"v{doc['version']} · {len(authors)} authors · {len(feeds)} automatic channels · {len(pages)-len(feeds)} manual channels")
    return authors


def install(current, candidate, history, rollback=False):
    prior = json.loads(current.read_text())
    previous, new = validate(prior), validate(candidate)
    if rollback:
        candidate["version"] = prior["version"] + 1
    check(candidate["version"] > prior["version"], "increase version")
    existing = {a["id"]:a for a in prior["authors"]}
    for a in candidate["authors"]:
        if a["id"] in existing and a != existing[a["id"]]:
            print("Review identity or ownership changes",a["id"])
    print("Added",sorted(new-previous),"Removed",sorted(previous-new))
    check(current.resolve() != history.resolve(),"backup must be a different path")
    with history.open("xb") as out:
        out.write(current.read_bytes())
    with tempfile.NamedTemporaryFile("w",dir=current.parent,delete=False) as new_file:
        json.dump(candidate,new_file,ensure_ascii=False,indent=2)
        new_file.write("\n")
    os.replace(new_file.name,current)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action",choices=("validate","install","rollback"))
    parser.add_argument("candidate",type=pathlib.Path,nargs="?",default=LIVE)
    parser.add_argument("--backup",type=pathlib.Path)
    parser.add_argument("--reviewed",action="store_true")
    args=parser.parse_args()
    data=json.loads(args.candidate.read_text())
    if args.action == "validate":
        validate(data)
    else:
        if not args.reviewed or not args.backup or ROOT in args.backup.resolve().parents:
            parser.error("Use a new --backup path outside the source tree and --reviewed after editorial review.")
        install(LIVE,data,args.backup,args.action=="rollback")


if __name__=="__main__":
    main()

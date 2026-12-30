"""Operator-side adapters. No authorization, hosting, timer or paid calls by default."""
import argparse
import datetime as dt
import json
import os
import pathlib
import re
import tempfile
import urllib.error
import urllib.parse as uri
import urllib.request as http

ROOT = pathlib.Path(__file__).resolve().parents[2]
DIRECTORY = ROOT / "AIReading/People/AuthorDirectory.json"


def verified(config, author_id, kind):
    author = next(a for a in config["authors"] if a["id"] == author_id)
    channel = next(x for x in author["sources"] if x["kind"] == kind)
    uid = channel.get("account", "")
    if not channel.get("grant") or not channel.get("feed", "").startswith("https://"):
        raise ValueError("Disabled until an approved account, rights record, and HTTPS destination are supplied")
    if not re.fullmatch(r"[0-9]+" if kind != "red" else r"[a-f0-9]{24}", uid):
        raise ValueError("A verified platform ID is required")
    profile = uri.urlsplit(channel["page"])
    expected = {"weibo": "weibo.com", "x": "x.com", "facebook": "www.facebook.com", "red": "www.xiaohongshu.com"}
    if profile.scheme != "https" or profile.netloc != expected[kind]:
        raise ValueError("Account does not match platform")
    handle = profile.path.rstrip("/").split("/")[-1]
    if not re.fullmatch("[a-zA-Z0-9_.-]+", handle) or (kind in ("red", "weibo") and uid != handle):
        raise ValueError("Account and page disagree")
    return uid, handle


def api_request(kind, uid, token):
    if not token or not uid.isdecimal():
        raise ValueError("No delegated credential or ID")
    headers = {"Authorization": "Bearer " + token}
    if kind == "x":
        path = f"https://api.x.com/2/users/{uid}/tweets"
        query = {"max_results": "20", "exclude": "retweets,replies", "expansions": "author_id",
                 "tweet.fields": "created_at,author_id,referenced_tweets,possibly_sensitive,note_tweet",
                 "user.fields": "username"}
    elif kind == "facebook":
        path = f"https://graph.facebook.com/v27.0/{uid}/posts"
        query = {"fields": "id,from,created_time,message,permalink_url,status_type", "limit": "20"}
    elif kind == "weibo":
        # This endpoint supports only the consenting author's own timeline.
        path = "https://api.weibo.com/2/statuses/user_timeline.json"
        query = {"uid": uid, "count": "5", "feature": "1", "access_token": token}
        headers = {}
    else:
        raise ValueError("No generic RED timeline API. Use a licensed export.")
    return http.Request(path + "?" + uri.urlencode(query), headers=headers)


class NoRedirect(http.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def read_api(req):
    # Do not use ambient browser cookies, proxies or redirects. Never log a request URL.
    with http.build_opener(http.ProxyHandler({}), NoRedirect()).open(req, timeout=15) as response:
        data = response.read(3_000_001)
        if len(data) > 3_000_000:
            raise ValueError("response too large")
        return json.loads(data)


def mid_to_bid(value):
    if not re.fullmatch("[0-9]{1,22}", value):
        raise ValueError("Invalid mid")
    alphabet = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
    result = ""
    while value:
        number, value = int(value[-7:]), value[:-7]
        block = ""
        while number:
            number, digit = divmod(number, 62)
            block = alphabet[digit] + block
        result = (block.zfill(4) if value else block or "0") + result
    return result


def transform(kind, uid, handle, person, payload, now):
    if any(k in payload for k in ("error", "errors", "error_code")):
        raise ValueError("Platform error")
    output = []
    if kind == "x" and payload.get("meta", {}).get("result_count") == 0 and "data" not in payload:
        payload["data"] = []
    records = payload[{"x": "data", "facebook": "data", "weibo": "statuses", "red": "notes"}[kind]]
    if not isinstance(records, list) or len(records) > 100:
        raise ValueError("Unexpected result")
    for row in records:
        if kind == "x":
            if not any(u["id"] == uid and u["username"].lower() == handle.lower()
                       for u in payload.get("includes", {}).get("users", [])):
                raise ValueError("X handle and account no longer agree")
            if row["author_id"] != uid or row.get("referenced_tweets") or row.get("possibly_sensitive") is not False:
                continue
            key, text, stamp = row["id"], row.get("note_tweet", {}).get("text") or row["text"], row["created_at"]
            if not key.isdecimal():
                continue
            link = f"https://x.com/{handle}/status/{key}"
        elif kind == "facebook":
            if row.get("from", {}).get("id") != uid or row.get("status_type") != "mobile_status_update":
                continue
            if not row["id"].startswith(uid + "_"):
                continue
            link = row["permalink_url"]
            key, text, stamp = link.split("/")[-1], row.get("message", ""), row["created_time"]
            if link != f"https://www.facebook.com/{handle}/posts/{key}" or not key.isalnum():
                continue
        elif kind == "weibo":
            if str(row["user"]["id"]) != uid or row.get("retweeted_status") or row.get("visible", {}).get("type") != 0:
                continue
            if row.get("in_reply_to_status_id") or row.get("isLongText"):
                continue
            key = mid_to_bid(row["idstr"])
            link = f"https://weibo.com/{uid}/{key}"
            text = row["text"]
            stamp = dt.datetime.strptime(row["created_at"], "%a %b %d %H:%M:%S %z %Y").isoformat()
        else:
            # Reviewed creator/partner export, not the e-commerce shop API.
            if row["author_id"] != uid or row["type"] != "original" or not row["public"] or row["sensitive"]:
                continue
            key, link, text, stamp = row["note_id"], row["url"], row["text"], row["created_at"]
            if not re.fullmatch("[a-f0-9]{24}", key) or link != f"https://www.xiaohongshu.com/explore/{key}":
                continue
        published = dt.datetime.fromisoformat(stamp.replace("Z", "+00:00"))
        if not published.tzinfo or published > now or not text.strip() or re.match(r"(?i)^(?:RT\b|via @|转发|//@|RE:|[“「])", text.strip()):
            continue
        # Publish only specifically licensed metadata and AI text. The app rechecks both.
        if not re.search(r"(?i)(?<![a-z])(?:ai|llm|gpt|chatgpt|openai|deepseek|qwen|anthropic|claude code|machine learning)(?![a-z])|人工智能|智能体|语言模型|大模型|深度学习|机器学习", re.sub(r"https?://\S+|@\S+", "", text)):
            continue
        output.append({"id": key, "authorID": uid, "link": link, "text": text[:280], "relation": "original",
                       "published": published.isoformat(), "sensitive": False})
    if records and not output:
        raise ValueError("No positively attributed records. Retain previous output until it expires.")
    return {"schema": 1, "platform": kind, "account": uid, "person": person,
            "generated": now.isoformat(), "items": output}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("person")
    cli.add_argument("kind", choices=["x","facebook","weibo","red"])
    cli.add_argument("output", type=pathlib.Path)
    cli.add_argument("--directory", type=pathlib.Path, default=DIRECTORY)
    mode = cli.add_mutually_exclusive_group(required=True)
    mode.add_argument("--approved-export", type=pathlib.Path)
    mode.add_argument("--authorized-live", action="store_true")
    args = cli.parse_args()
    if ROOT in args.output.resolve().parents or args.output.exists() and args.output.is_symlink():
        raise SystemExit("Write outside the source tree.")
    try:
        uid, handle = verified(json.loads(args.directory.read_text()), args.person, args.kind)
        if args.approved_export:
            raw = json.loads(args.approved_export.read_text())
        else:
            raw = read_api(api_request(args.kind, uid, os.environ.get("SHIDU_PROVIDER_TOKEN")))
        bundle = transform(args.kind, uid, handle, args.person, raw, dt.datetime.now(dt.timezone.utc))
        with tempfile.NamedTemporaryFile(dir=args.output.parent, mode="w", delete=False) as fp:
            json.dump(bundle, fp, ensure_ascii=False)
        os.replace(fp.name, args.output)
        print("Verified public records", len(bundle["items"]))
    except urllib.error.HTTPError as e:
        raise SystemExit(f"Provider HTTP {e.code}. Check access or quota. No overwrite.")
    except Exception as e:
        raise SystemExit(f"Cannot publish ({type(e).__name__}). Check configuration or response. No overwrite.")


if __name__ == "__main__":
    main()

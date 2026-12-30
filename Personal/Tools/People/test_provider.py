import copy
import datetime as dt
import json
import pathlib
import tempfile
import unittest
import directory
import provider


class TestPublishing(unittest.TestCase):
    def test_update_rollback(self):
        original = json.loads(directory.LIVE.read_text())
        with tempfile.TemporaryDirectory() as t:
            root = pathlib.Path(t)
            current = root/"live.json"
            current.write_text(json.dumps(original))
            changed = copy.deepcopy(original)
            changed["version"] += 1
            changed["authors"].pop()
            directory.install(current,changed,root/"v1")
            self.assertEqual(json.loads(current.read_text()),changed)
            directory.install(current,json.loads((root/"v1").read_text()),root/"v2",True)
            result = json.loads(current.read_text())
            self.assertEqual(original["authors"],result["authors"])
            self.assertGreater(result["version"],changed["version"])
            with self.assertRaises(ValueError):
                directory.install(current,original,root/"invalid")
            changed["authors"].append(changed["authors"][0])
            with self.assertRaises(ValueError):
                directory.validate(changed)

    def test_adapters(self):
        date = "2026-01-01T00:00:00Z"
        raw = {
            "x":{"includes":{"users":[{"id":"56","username":"tester"}]},"data":[
                 {"id":"77","text":"AI model","created_at":date,"author_id":"56","possibly_sensitive":False},
                 {"id":"78","author_id":"56","referenced_tweets":[{"type":"quoted"}]},
                 {"id":"79","author_id":"55"}]},
            "facebook":{"data":[{"id":"56_77","from":{"id":"56"},"status_type":"mobile_status_update",
                         "permalink_url":"https://www.facebook.com/tester/posts/77","created_time":date,"message":"machine learning"},
                         {"from":{"id":"56"},"status_type":"shared_story"}]},
            "weibo":{"statuses":[{"user":{"id":56},"idstr":"10000001","created_at":"Thu Jan 01 00:00:00 +0000 2026",
                      "text":"人工智能","visible":{"type":0}},{"user":{"id":56},"retweeted_status":{"id":1}}]},
            "red":{"notes":[{"author_id":"56","note_id":"a"*24,"url":"https://www.xiaohongshu.com/explore/"+"a"*24,
                    "type":"original","public":True,"sensitive":False,"text":"大模型","created_at":date}]}}
        now = dt.datetime(2026,12,30,tzinfo=dt.timezone.utc)
        for p, records in raw.items():
            with self.subTest(platform=p):
                result = provider.transform(p,"56","tester","lab",records,now)
                self.assertEqual(len(result["items"]),1)
                self.assertEqual(result["items"][0]["authorID"],"56")
                with self.assertRaises(ValueError):
                    provider.transform(p,"88","tester","lab",records,now)
                if p!="red":
                    r=provider.api_request(p,"56","fake-unit-input")
                    self.assertEqual(r.type,"https")
        with self.assertRaises(ValueError):
            provider.api_request("red","56","test")
        with self.assertRaises(ValueError):
            provider.verified(json.loads(directory.LIVE.read_text()),"thibault-sottiaux","x")

if __name__=="__main__":
    unittest.main()

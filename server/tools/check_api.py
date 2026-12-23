"""管理伺服器 API 檢查：權限、題庫、紀錄、排行榜、同步中繼。用法：先 python main.py --web（VRS_KEY=dev），再執行本檔。"""
import json
import urllib.request
B = "http://127.0.0.1:48061"


def call(p, body=None, tok="", key=""):
    h = {"Content-Type": "application/json", "X-Token": tok, "X-Key": key}
    r = urllib.request.Request(B + p, None if body is None else json.dumps(body).encode(), h)
    try:
        return 200, json.loads(urllib.request.urlopen(r, timeout=10).read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def login(uid):
    return call("/api/login", {"uid": uid, "pin": "1234", "device": {"id": "test-api", "platform": "test", "version": "0"}})[1]["token"]


ok = bad = 0


def t(name, cond, info=""):
    global ok, bad
    ok, bad = ok + bool(cond), bad + (not cond)
    print("OK " if cond else "BAD", name, "" if cond else info)


a, te, st = login("demo_admin"), login("demo_teacher"), login("demo_s1")
me = call("/api/me", tok=st)[1]["user"]
t("學員權限 11 項", len(me["perms"]) == 11 and me["perms"]["QBANK"] == 0, me)
t("錯 PIN 擋下", call("/api/login", {"uid": "demo_s1", "pin": "9999"})[0] == 400)
t("學員不能看題庫管理", call("/api/admin/places", tok=st)[0] == 400)
t("學員不能管帳號", call("/api/admin/users", tok=st)[0] == 400)
t("指導員不能管帳號", call("/api/admin/users", tok=te)[0] == 400)
t("沒登入不能看紀錄", call("/api/records")[0] == 400)
t("學員不能看別人紀錄", call("/api/records?uid=demo_s2", tok=st)[0] == 400)
P = {"zh": "測試題_API", "en": "Test", "lat": 25, "lon": 121, "clue1": "線索"}
t("缺線索擋下", call("/api/admin/place", dict(P, clue1=""), te)[0] == 400)
t("座標錯擋下", call("/api/admin/place", dict(P, lat=999), te)[0] == 400)
t("指導員新增題目", call("/api/admin/place", P, te)[0] == 200)
row = [x for x in call("/api/admin/places", tok=te)[1]["places"] if x["zh"] == "測試題_API"][0]
t("程式拿得到題目", any(x["zh"] == "測試題_API" and x["clues"] == ["線索"] for x in call("/api/places")[1]["places"]))
call("/api/admin/place", dict(P, id=row["id"], active=False), te)
t("停用後不出題", all(x["zh"] != "測試題_API" for x in call("/api/places")[1]["places"]))
t("刪除題目", call("/api/admin/place/delete", {"id": row["id"]}, te)[0] == 200)
R = {"rid": "test-api-1", "kind": "seek_total", "item": "定點尋蹤 總成績", "score": 1, "total": 5500, "at": "2026-12-01 10:00:00"}
t("上傳紀錄", call("/api/records", {"records": [R]}, st)[1]["saved"] == ["test-api-1"])
n = len(call("/api/records", tok=st)[1]["records"])
call("/api/records", {"records": [R]}, st)
rs = call("/api/records", tok=st)[1]["records"]
t("重送不重複", len(rs) == n)
call("/api/admin/record/delete", {"id": [x for x in rs if x["rid"] == "test-api-1"][0]["id"]}, a)
rk = call("/api/rank", tok=st)[1]["rank"]
t("排行榜", rk["seek_total"] and rk["seek_total"][0]["score"] >= rk["seek_total"][-1]["score"], rk)
g = call("/api/gaze", tok=st)[1]["rows"]
t("熱點座標", 0 <= call("/api/gaze/one?id=%d" % g[0]["id"], tok=st)[1]["row"]["points"][0][0] <= 1)
room = "ab" * 12
t("同步中繼", call("/api/sync", {"room": room, "side": "host", "d": "QUJD"})[0] == 200 and call("/api/sync?room=%s&side=host" % room)[1]["d"] == "QUJD")
t("同步格式錯擋下", call("/api/sync", {"room": "../x", "side": "host", "d": "Q"})[0] == 400)
t("CSV 匯出權限", call("/api/admin/export.csv", tok=te)[0] == 400)
print("通過 %d、失敗 %d" % (ok, bad))

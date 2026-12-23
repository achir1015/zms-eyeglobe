"""業務邏輯：登入（網頁密碼／頭盔 PIN 碼）、權限、帳號維護、裝置、使用紀錄、使用報表、操作紀錄。"""
import csv
import io
import json
import re
import secrets
from datetime import datetime

from . import passwords, seed
from .schema import FUNC_NAMES, FUNCS, LEVEL_NAMES, ROLES

UID_RE = re.compile(r"^[A-Za-z0-9_.\-]{2,30}$")


class BizError(Exception):
    """可以直接顯示給使用者的錯誤。"""


class Core:
    def __init__(self, db):
        self.db = db

    # ------------------------------------------------------------ 單位
    def company(self):
        return self.db.row("SELECT * FROM sys_company WHERE id=1") or {}

    def save_company(self, me, d):
        self.need(me, "USER", 2)
        self.db.exec("UPDATE sys_company SET name=%s, phone=%s, address=%s, contact=%s, show_users=%s, pass_score=%s "
                     "WHERE id=1", (str(d.get("name", "")).strip()[:120] or "資料助秘眼動查詢遊戲", str(d.get("phone", ""))[:40],
                                    str(d.get("address", ""))[:200], str(d.get("contact", ""))[:60],
                                    1 if d.get("show_users", True) else 0, int(d.get("pass_score") or 60)))
        self.audit(me, "company", "", "修改單位設定")

    # ------------------------------------------------------------ 權限
    def perms(self, uid):
        got = {r["func"]: int(r["lvl"]) for r in self.db.rows("SELECT func, lvl FROM sys_user_perm WHERE uid=%s", (uid,))}
        return {f[0]: got.get(f[0], 0) for f in FUNCS}

    def need(self, me, func, lvl=1):
        if me is None:
            raise BizError("請先登入")
        if me.get("local"):
            return                                # 本機管理視窗（開伺服器的電腦本人）
        if int(me["perms"].get(func, 0)) < lvl:
            raise BizError("您沒有「%s」的%s權限" % (FUNC_NAMES.get(func, func), LEVEL_NAMES.get(lvl, "")))

    def public_user(self, u):
        return {"uid": u["uid"], "name": u["name"], "role": u["role"], "role_name": ROLES.get(u["role"], ("",))[0],
                "dept": u.get("dept", ""), "perms": self.perms(u["uid"])}

    # ------------------------------------------------------------ 登入
    def login(self, uid, pw=None, pin=None, device=None, ip=""):
        uid = str(uid or "").strip()
        u = self.db.row("SELECT * FROM sys_user WHERE uid=%s AND active=1", (uid,))
        if not u:
            raise BizError("帳號不存在或已停用")
        if uid != "guest":
            if pin is not None:
                if not u["pin_hash"] or not passwords.verify(str(pin), u["pin_hash"]):
                    raise BizError("PIN 碼不正確")
            elif not passwords.verify(str(pw or ""), u["pw_hash"]):
                raise BizError("密碼不正確")
        dev_id = ""
        if device:
            dev_id = self.touch_device(device, ip, uid)
            if not self.db.value("SELECT allowed FROM vr_device WHERE device_id=%s", (dev_id,)):
                raise BizError("這台裝置已被管理員停用連線")
        token = secrets.token_urlsafe(32)
        self.db.exec("INSERT INTO sys_session (token, uid, device_id) VALUES (%s,%s,%s)", (token, uid, dev_id))
        self.db.exec("UPDATE sys_user SET last_login=NOW() WHERE uid=%s", (uid,))
        self.db.exec("DELETE FROM sys_session WHERE last_seen < NOW() - INTERVAL 30 DAY")
        self.audit({"uid": uid}, "login", dev_id, "頭盔 PIN 登入" if pin is not None else "密碼登入")
        return token, self.public_user(u)

    def session(self, token):
        if not token:
            return None
        s = self.db.row("SELECT s.uid, s.device_id FROM sys_session s JOIN sys_user u ON u.uid=s.uid "
                        "WHERE s.token=%s AND u.active=1", (token,))
        if not s:
            return None
        self.db.exec("UPDATE sys_session SET last_seen=NOW() WHERE token=%s", (token,))
        u = self.db.row("SELECT * FROM sys_user WHERE uid=%s", (s["uid"],))
        me = self.public_user(u)
        me["device_id"] = s["device_id"]
        me["token"] = token
        return me

    def logout(self, token):
        self.db.exec("DELETE FROM sys_session WHERE token=%s", (token,))

    def brief_users(self):
        """VR 登入畫面的帳號清單（只有帳號、姓名、單位、角色；管理員可在單位設定關閉）。"""
        if not int(self.company().get("show_users", 1)):
            return []
        return [{"uid": r["uid"], "name": r["name"], "dept": r["dept"], "role": r["role"],
                 "role_name": ROLES.get(r["role"], ("",))[0], "has_pin": bool(r["pin_hash"]) or r["uid"] == "guest"}
                for r in self.db.rows("SELECT uid, name, dept, role, pin_hash FROM sys_user WHERE active=1 "
                                      "ORDER BY FIELD(role,'student','teacher','admin','guest'), dept, uid")]

    # ------------------------------------------------------------ 帳號維護
    def users(self, me):
        self.need(me, "USER", 2)
        out = []
        for r in self.db.rows("SELECT uid, name, role, dept, active, demo, last_login, created_at, "
                              "pin_hash<>'' AS has_pin FROM sys_user ORDER BY demo, role, dept, uid"):
            r["perms"] = self.perms(r["uid"])
            r["role_name"] = ROLES.get(r["role"], ("",))[0]
            r["records"] = int(self.db.value("SELECT COUNT(*) FROM vr_record WHERE uid=%s", (r["uid"],)) or 0)
            out.append(r)
        return out

    def save_user(self, me, d):
        self.need(me, "USER", 2)
        uid = str(d.get("uid", "")).strip()
        is_new = bool(d.get("is_new"))
        if not UID_RE.match(uid):
            raise BizError("帳號要 2～30 個英文字母、數字或 _ . -")
        name = str(d.get("name", "")).strip()[:60]
        if not name:
            raise BizError("請輸入姓名")
        role = d.get("role") if d.get("role") in ROLES else "student"
        exists = self.db.value("SELECT COUNT(*) FROM sys_user WHERE uid=%s", (uid,))
        if is_new and exists:
            raise BizError("帳號 %s 已經有人使用" % uid)
        if not is_new and not exists:
            raise BizError("找不到帳號 %s" % uid)
        pw = str(d.get("pw") or "")
        pin = str(d.get("pin") or "")
        if pin and not re.match(r"^\d{4,6}$", pin):
            raise BizError("PIN 碼要 4～6 位數字")
        if pw and len(pw) < 4:
            raise BizError("密碼至少 4 個字")
        if is_new:
            if not pw:
                pw = pin or "1234"
            self.db.exec("INSERT INTO sys_user (uid, name, pw_hash, pin_hash, role, dept, active) VALUES (%s,%s,%s,%s,%s,%s,%s)",
                         (uid, name, passwords.make(pw), passwords.make(pin or "1234"), role,
                          str(d.get("dept", ""))[:40], 1 if d.get("active", True) else 0))
        else:
            if uid == me.get("uid") and not d.get("active", True):
                raise BizError("不能停用自己的帳號")
            self.db.exec("UPDATE sys_user SET name=%s, role=%s, dept=%s, active=%s WHERE uid=%s",
                         (name, role, str(d.get("dept", ""))[:40], 1 if d.get("active", True) else 0, uid))
            if pw:
                self.db.exec("UPDATE sys_user SET pw_hash=%s WHERE uid=%s", (passwords.make(pw), uid))
            if pin:
                self.db.exec("UPDATE sys_user SET pin_hash=%s WHERE uid=%s", (passwords.make(pin), uid))
        perms = d.get("perms") or ROLES[role][1]
        perms = {f[0]: max(0, min(2, int(perms.get(f[0], 0)))) for f in FUNCS}
        if uid == me.get("uid") and perms["USER"] < 2 and not me.get("local"):
            raise BizError("不能拿掉自己的帳號管理權限")
        seed.write_perms(self.db, uid, perms)
        if not d.get("active", True):
            self.db.exec("DELETE FROM sys_session WHERE uid=%s", (uid,))
        self.audit(me, "user_new" if is_new else "user_edit", uid, "%s %s" % (name, ROLES[role][0]))
        return uid

    def delete_user(self, me, uid):
        self.need(me, "USER", 2)
        if uid == me.get("uid"):
            raise BizError("不能刪除自己的帳號")
        n = int(self.db.value("SELECT COUNT(*) FROM vr_record WHERE uid=%s", (uid,)) or 0) \
            + int(self.db.value("SELECT COUNT(*) FROM eye_calib WHERE uid=%s", (uid,)) or 0) \
            + int(self.db.value("SELECT COUNT(*) FROM eye_gaze WHERE uid=%s", (uid,)) or 0)
        if n:
            raise BizError("這個帳號有 %d 筆使用紀錄，請改成「停用」以保留成績" % n)
        self.db.exec("DELETE FROM sys_user_perm WHERE uid=%s", (uid,))
        self.db.exec("DELETE FROM sys_session WHERE uid=%s", (uid,))
        self.db.exec("DELETE FROM sys_user WHERE uid=%s", (uid,))
        self.audit(me, "user_del", uid, "")

    def change_own(self, me, d):
        """自己改密碼／PIN 碼（網頁）。"""
        if me is None or me.get("local"):
            raise BizError("請用帳號登入後再修改")
        u = self.db.row("SELECT pw_hash FROM sys_user WHERE uid=%s", (me["uid"],))
        if not passwords.verify(str(d.get("old", "")), u["pw_hash"]):
            raise BizError("目前密碼不正確")
        if d.get("pw"):
            self.db.exec("UPDATE sys_user SET pw_hash=%s WHERE uid=%s", (passwords.make(str(d["pw"])), me["uid"]))
        if d.get("pin"):
            if not re.match(r"^\d{4,6}$", str(d["pin"])):
                raise BizError("PIN 碼要 4～6 位數字")
            self.db.exec("UPDATE sys_user SET pin_hash=%s WHERE uid=%s", (passwords.make(str(d["pin"])), me["uid"]))
        self.audit(me, "own_pw", me["uid"], "")

    # ------------------------------------------------------------ 裝置
    def touch_device(self, dev, ip, uid=""):
        dev_id = re.sub(r"[^A-Za-z0-9_\-]", "", str(dev.get("id", "")))[:64]
        if not dev_id:
            return ""
        if self.db.value("SELECT COUNT(*) FROM vr_device WHERE device_id=%s", (dev_id,)):
            self.db.exec("UPDATE vr_device SET platform=%s, version=%s, ip=%s, uid=IF(%s='',uid,%s), last_seen=NOW() "
                         "WHERE device_id=%s", (str(dev.get("platform", ""))[:40], str(dev.get("version", ""))[:20],
                                                ip, uid, uid, dev_id))
        else:
            n = int(self.db.value("SELECT COUNT(*) FROM vr_device") or 0) + 1
            self.db.exec("INSERT INTO vr_device (device_id, name, platform, version, ip, uid, last_seen) "
                         "VALUES (%s,%s,%s,%s,%s,%s,NOW())",
                         (dev_id, str(dev.get("name") or "頭盔裝置 %d 號" % n)[:80], str(dev.get("platform", ""))[:40],
                          str(dev.get("version", ""))[:20], ip, uid))
        return dev_id

    def devices(self, me):
        self.need(me, "USER", 2)
        return self.db.rows("SELECT d.*, u.name AS uname FROM vr_device d LEFT JOIN sys_user u ON u.uid=d.uid "
                            "ORDER BY d.last_seen DESC")

    def save_device(self, me, d):
        self.need(me, "USER", 2)
        self.db.exec("UPDATE vr_device SET name=%s, allowed=%s WHERE device_id=%s",
                     (str(d.get("name", ""))[:80], 1 if d.get("allowed", True) else 0, str(d.get("device_id", ""))))
        if not d.get("allowed", True):
            self.db.exec("DELETE FROM sys_session WHERE device_id=%s", (str(d.get("device_id", "")),))
        self.audit(me, "device", str(d.get("device_id", "")), str(d.get("name", "")))

    # ------------------------------------------------------------ 使用紀錄
    def add_records(self, me, recs):
        """頭盔端上傳（離線時先存起來，連上後補送；rid 相同不會重複）。只能上傳自己的紀錄。"""
        if me is None:
            raise BizError("請先登入")
        rows = []
        for r in recs or []:
            rid = re.sub(r"[^A-Za-z0-9_\-]", "", str(r.get("rid", "")))[:48]
            if not rid:
                continue
            at = str(r.get("at", "")).replace("T", " ")[:19]
            try:
                datetime.strptime(at, "%Y-%m-%d %H:%M:%S")
            except ValueError:
                at = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
            rows.append((rid, me["uid"], str(r.get("kind", ""))[:20], str(r.get("item", ""))[:120],
                         int(r.get("score") or 0), int(r.get("total") or 0), at, me.get("device_id", "")))
        self.db.exec_many("INSERT IGNORE INTO vr_record (rid, uid, kind, item, score, total, at, device_id) "
                          "VALUES (%s,%s,%s,%s,%s,%s,%s,%s)", rows)
        return [r[0] for r in rows]

    def records(self, me, uid="", kind="", date_from="", date_to="", limit=500):
        if uid != me.get("uid") or not uid:
            if not uid and not (me.get("local") or me["perms"].get("REPT", 0) >= 1):
                uid = me["uid"]
            elif uid and uid != me.get("uid"):
                self.need(me, "REPT", 1)
        sql = ("SELECT r.id, r.rid, r.uid, u.name, u.dept, r.kind, r.item, r.score, r.total, r.at, r.device_id, "
               "d.name AS device FROM vr_record r LEFT JOIN sys_user u ON u.uid=r.uid "
               "LEFT JOIN vr_device d ON d.device_id=r.device_id WHERE 1=1")
        args = []
        if uid:
            sql += " AND r.uid=%s"
            args.append(uid)
        if kind:
            sql += " AND r.kind=%s"
            args.append(kind)
        if date_from:
            sql += " AND r.at >= %s"
            args.append(date_from + " 00:00:00")
        if date_to:
            sql += " AND r.at <= %s"
            args.append(date_to + " 23:59:59")
        sql += " ORDER BY r.at DESC LIMIT %d" % max(1, min(5000, int(limit)))
        return self.db.rows(sql, args)

    def delete_record(self, me, rec_id):
        self.need(me, "REPT", 2)
        self.db.exec("DELETE FROM vr_record WHERE id=%s", (int(rec_id),))
        self.audit(me, "record_del", str(rec_id), "")

    def report(self, me):
        """每位使用者：筆數、平均得分率、及格筆數、最近一次。"""
        self.need(me, "REPT", 1)
        ps = int(self.company().get("pass_score", 60))
        rows = self.db.rows(
            "SELECT u.uid, u.name, u.dept, u.role, COUNT(r.id) AS n, "
            "ROUND(AVG(r.score / NULLIF(r.total,0)) * 100) AS avg, "
            "SUM(r.total > 0 AND r.score * 100 >= r.total * %s) AS passed, MAX(r.at) AS last_at "
            "FROM sys_user u LEFT JOIN vr_record r ON r.uid=u.uid WHERE u.role IN ('student','teacher') "
            "GROUP BY u.uid ORDER BY u.dept, u.uid", (ps,))
        for r in rows:
            r["avg"] = int(r["avg"] or 0)
            r["passed"] = int(r["passed"] or 0)
        return {"pass_score": ps, "rows": rows}

    def rank(self, days=0):
        """排行榜：每個遊戲每位使用者的最高總分（各取前 10 名）。"""
        out = {}
        for kind in ("seek_total", "person_total", "typing_total"):
            args = [kind]
            sql = ("SELECT r.uid, u.name, MAX(r.score) AS score, MAX(r.total) AS total, COUNT(*) AS n FROM vr_record r "
                   "JOIN sys_user u ON u.uid=r.uid WHERE r.kind LIKE CONCAT(%s,'%%')")
            if days:
                sql += " AND r.at >= NOW() - INTERVAL %s DAY"
                args.append(int(days))
            out[kind] = self.db.rows(sql + " GROUP BY r.uid, u.name ORDER BY score DESC LIMIT 10", args)
        return out

    # ------------------------------------------------------------ 自訂題庫
    def places(self, me=None, every=False):
        """every＝含停用（管理用，要題庫維護權限）；否則只給程式出題用的啟用題目。"""
        if every:
            self.need(me, "QBANK", 1)
            return self.db.rows("SELECT * FROM eq_place ORDER BY id DESC")
        return [{"id": "c%d" % r["id"], "zh": r["zh"], "en": r["en"] or r["zh"], "wiki": r["en"], "lat": float(r["lat"]),
                 "lon": float(r["lon"]), "span": int(r["span"]), "clues": [c for c in (r["clue1"], r["clue2"], r["clue3"]) if c],
                 "fact": r["fact"], "custom": True} for r in self.db.rows("SELECT * FROM eq_place WHERE active=1 ORDER BY id")]

    def save_place(self, me, d):
        self.need(me, "QBANK", 2)
        zh = str(d.get("zh", "")).strip()[:60]
        clue = str(d.get("clue1", "")).strip()[:200]
        if not zh or not clue:
            raise BizError("請輸入中文名稱和至少一條線索")
        try:
            lat, lon, span = float(d.get("lat")), float(d.get("lon")), int(d.get("span") or 2400)
        except (TypeError, ValueError):
            raise BizError("緯度、經度要填數字")
        if not (-85 <= lat <= 85 and -180 <= lon <= 180):
            raise BizError("緯度要在 -85～85，經度要在 -180～180")
        vals = (zh, str(d.get("en", "")).strip()[:80], lat, lon, max(600, min(20000, span)), clue,
                str(d.get("clue2", ""))[:200], str(d.get("clue3", ""))[:200], str(d.get("fact", ""))[:300],
                1 if d.get("active", True) else 0)
        if d.get("id"):
            self.db.exec("UPDATE eq_place SET zh=%s, en=%s, lat=%s, lon=%s, span=%s, clue1=%s, clue2=%s, clue3=%s, fact=%s, "
                         "active=%s, demo=0 WHERE id=%s", vals + (int(d["id"]),))
        else:
            self.db.exec("INSERT INTO eq_place (zh, en, lat, lon, span, clue1, clue2, clue3, fact, active, uid) "
                         "VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)", vals + (me.get("uid", ""),))
        self.audit(me, "place", zh, "修改題目" if d.get("id") else "新增題目")

    def delete_place(self, me, pid):
        self.need(me, "QBANK", 2)
        zh = self.db.value("SELECT zh FROM eq_place WHERE id=%s", (int(pid),))
        self.db.exec("DELETE FROM eq_place WHERE id=%s", (int(pid),))
        self.audit(me, "place_del", zh or "", "刪除題目")

    def export_csv(self, me):
        self.need(me, "REPT", 2)
        buf = io.StringIO()
        w = csv.writer(buf)
        w.writerow(["帳號", "姓名", "單位", "類別", "項目", "得分", "滿分", "得分率", "完成時間", "裝置"])
        for r in self.records(me, limit=5000):
            pct = round(r["score"] * 100 / r["total"]) if r["total"] else ""
            w.writerow([r["uid"], r["name"] or "", r["dept"] or "", r["kind"], r["item"], r["score"], r["total"], pct,
                        r["at"], r["device"] or ""])
        self.audit(me, "export", "", "匯出使用紀錄 CSV")
        return "﻿" + buf.getvalue()

    # ------------------------------------------------------------ 眼動校正、注視熱點
    @staticmethod
    def _rid(b):
        return re.sub(r"[^A-Za-z0-9_\-]", "", str(b.get("rid", "")))[:48]

    @staticmethod
    def _at(b):
        at = str(b.get("at", "")).replace("T", " ")[:19]
        try:
            datetime.strptime(at, "%Y-%m-%d %H:%M:%S")
            return at
        except ValueError:
            return datetime.now().strftime("%Y-%m-%d %H:%M:%S")

    def _scope(self, me, uid, func):
        """查別人的資料要該功能「維護」等級或報表權限；沒指定 uid 且沒權限 → 只看自己。"""
        wide = me.get("local") or int(me["perms"].get(func, 0)) >= 2 or int(me["perms"].get("REPT", 0)) >= 1
        if uid and uid != me.get("uid") and not wide:
            raise BizError("您只能查看自己的資料")
        return uid if (uid or wide) else me.get("uid")

    def add_calib(self, me, b):
        if me is None:
            raise BizError("請先登入")
        rid = self._rid(b)
        if not rid:
            raise BizError("缺少紀錄代號")
        self.db.exec("INSERT IGNORE INTO eye_calib (rid, uid, at, points, err_deg, max_deg, source, detail, device_id) "
                     "VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                     (rid, me["uid"], self._at(b), int(b.get("points") or 0), float(b.get("err_deg") or 0),
                      float(b.get("max_deg") or 0), str(b.get("source", ""))[:20],
                      json.dumps(b.get("detail") or [], ensure_ascii=False)[:20000], me.get("device_id", "")))
        return rid

    def calibs(self, me, uid="", limit=300):
        uid = self._scope(me, uid, "CALIB")
        sql = ("SELECT c.id, c.uid, u.name, u.dept, c.at, c.points, c.err_deg, c.max_deg, c.source, c.detail, d.name AS device "
               "FROM eye_calib c LEFT JOIN sys_user u ON u.uid=c.uid LEFT JOIN vr_device d ON d.device_id=c.device_id")
        args = []
        if uid:
            sql += " WHERE c.uid=%s"
            args.append(uid)
        return self.db.rows(sql + " ORDER BY c.at DESC LIMIT %d" % max(1, min(3000, limit)), args)

    def add_gaze(self, me, b):
        if me is None:
            raise BizError("請先登入")
        rid = self._rid(b)
        pts = b.get("points") or []
        if not rid or not isinstance(pts, list):
            raise BizError("資料格式錯誤")
        pts = pts[:20000]
        self.db.exec("INSERT IGNORE INTO eye_gaze (rid, uid, at, scene, secs, n, fixations, points, source, device_id) "
                     "VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)",
                     (rid, me["uid"], self._at(b), str(b.get("scene", ""))[:60], float(b.get("secs") or 0), len(pts),
                      int(b.get("fixations") or 0), json.dumps(pts), str(b.get("source", ""))[:20], me.get("device_id", "")))
        return rid

    def gazes(self, me, uid="", limit=300):
        uid = self._scope(me, uid, "HEAT")
        sql = ("SELECT g.id, g.uid, u.name, u.dept, g.at, g.scene, g.secs, g.n, g.fixations, g.source "
               "FROM eye_gaze g LEFT JOIN sys_user u ON u.uid=g.uid")
        args = []
        if uid:
            sql += " WHERE g.uid=%s"
            args.append(uid)
        return self.db.rows(sql + " ORDER BY g.at DESC LIMIT %d" % max(1, min(3000, limit)), args)

    def gaze_one(self, me, gid):
        r = self.db.row("SELECT g.*, u.name FROM eye_gaze g LEFT JOIN sys_user u ON u.uid=g.uid WHERE g.id=%s", (gid,))
        if not r:
            raise BizError("找不到這筆熱點")
        self._scope(me, r["uid"], "HEAT")
        r["points"] = json.loads(r["points"] or "[]")
        return r

    # ------------------------------------------------------------ 範例資料、紀錄
    def demo(self, me, action):
        self.need(me, "USER", 2)
        if action == "seed":
            seed.seed_demo(self.db)
            self.audit(me, "demo", "", "建立範例帳號與紀錄")
            return "已建立虛擬測試用範例帳號與使用紀錄（網頁密碼 demo123、頭盔 PIN 碼 1234）"
        n = seed.remove_demo(self.db)
        self.audit(me, "demo", "", "清除範例資料")
        return "已清除 %d 個範例帳號與範例紀錄" % n

    def need_setup(self):
        """還沒有任何「非範例」的管理員 → 管理網頁先請使用者建立自己的管理員帳號。"""
        return not self.db.value("SELECT COUNT(*) FROM sys_user u JOIN sys_user_perm p ON p.uid=u.uid "
                                 "WHERE u.demo=0 AND u.active=1 AND p.func='USER' AND p.lvl=2")

    def audit(self, me, action, target, detail):
        try:
            self.db.exec("INSERT INTO sys_audit_log (uid, action, target, detail) VALUES (%s,%s,%s,%s)",
                         ((me or {}).get("uid", "") or ("本機" if (me or {}).get("local") else ""), action,
                          str(target)[:80], detail if isinstance(detail, str) else json.dumps(detail, ensure_ascii=False)))
        except Exception:
            pass

    def audit_log(self, me, limit=300):
        self.need(me, "USER", 2)
        return self.db.rows("SELECT * FROM sys_audit_log ORDER BY id DESC LIMIT %s", (int(limit),))

    def stats(self):
        return {"users": int(self.db.value("SELECT COUNT(*) FROM sys_user WHERE active=1") or 0),
                "records": int(self.db.value("SELECT COUNT(*) FROM vr_record") or 0),
                "calibs": int(self.db.value("SELECT COUNT(*) FROM eye_calib") or 0),
                "gazes": int(self.db.value("SELECT COUNT(*) FROM eye_gaze") or 0),
                "places": int(self.db.value("SELECT COUNT(*) FROM eq_place WHERE active=1") or 0),
                "devices": int(self.db.value("SELECT COUNT(*) FROM vr_device") or 0),
                "online": int(self.db.value("SELECT COUNT(*) FROM vr_device WHERE last_seen > NOW() - INTERVAL 3 MINUTE") or 0),
                "today": int(self.db.value("SELECT COUNT(*) FROM vr_record WHERE at >= CURDATE()") or 0)}

    def meta(self):
        return {"funcs": [{"code": f[0], "name": f[1], "desc": f[2]} for f in FUNCS],
                "roles": {k: {"name": v[0], "perms": v[1]} for k, v in ROLES.items()},
                "levels": LEVEL_NAMES}

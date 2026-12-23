"""資料助秘眼動查詢遊戲管理伺服器 — 程式進入點。

視窗模式（預設）：開管理視窗；資料庫與區網伺服器一起啟動，關視窗就全部停止。
  Quest 要上傳紀錄時請讓這個視窗開著（可以縮小）。
背景模式：ZMSGlobeServer.exe --background --parent=<PID>
  由電腦版「資料助秘眼動查詢遊戲」自動帶起，沒有視窗；遊戲關閉時自動停止。
網頁測試：python main.py --web（不開視窗，印出管理網址）
"""
import os
import sys
import threading
import time


def _arg(name, default=""):
    for a in sys.argv[1:]:
        if a == "--" + name:
            return "1"
        if a.startswith("--" + name + "="):
            return a.split("=", 1)[1]
    return default


def _log_to_file():
    if getattr(sys, "frozen", False):
        from vrs.settings import data_dir
        f = open(os.path.join(data_dir(), "server.log"), "a", encoding="utf-8", buffering=1)
        sys.stdout = sys.stderr = f


def _parent_alive(pid):
    if os.name == "nt":
        import ctypes
        k = ctypes.windll.kernel32
        h = k.OpenProcess(0x1000, False, int(pid))          # PROCESS_QUERY_LIMITED_INFORMATION
        if not h:
            return False
        code = ctypes.c_ulong()
        k.GetExitCodeProcess(h, ctypes.byref(code))
        k.CloseHandle(h)
        return code.value == 259                            # STILL_ACTIVE
    try:
        os.kill(int(pid), 0)
        return True
    except OSError:
        return False


def _start():
    from vrs import api
    api.start_database()
    return api, api.serve()


def run_background(parent):
    from vrs import single
    if not single.acquire(wait=3):
        return                                              # 已經有一份伺服器在跑（視窗或背景）
    _log_to_file()
    api, httpd = _start()
    print("背景伺服器啟動 port=%d parent=%s" % (httpd.server_address[1], parent), flush=True)
    try:
        while not parent or _parent_alive(parent):
            time.sleep(2)
    finally:
        httpd.shutdown()
        api.stop_database()


def run_web():
    os.environ.setdefault("VRS_KEY", "dev")
    from vrs import api
    api.KEY = os.environ["VRS_KEY"]
    api_, httpd = _start()
    print("READY http://127.0.0.1:%d/?k=%s error=%s" % (httpd.server_address[1], api.KEY, api.STATE["error"]), flush=True)
    try:
        threading.Event().wait()
    except KeyboardInterrupt:
        pass
    finally:
        api.stop_database()


def run_desktop():
    from vrs import APP_NAME, single
    if not single.acquire(wait=3):
        # 已有伺服器在跑（多半是遊戲在背景帶起的）→ 用瀏覽器開管理網頁
        import webbrowser
        from vrs.settings import Settings
        webbrowser.open("http://127.0.0.1:%d/%s" % (Settings.load().http_port, ""))
        single.activate_existing()
        sys.exit(0)
    _log_to_file()
    if os.name == "nt":
        try:
            import ctypes
            ctypes.windll.shell32.SetCurrentProcessExplicitAppUserModelID("ZMS.GlobeServer")
        except Exception:
            pass
    import webview
    from vrs import api
    from vrs.settings import data_dir
    db_thread = threading.Thread(target=api.start_database, daemon=True)
    db_thread.start()
    httpd = api.serve()
    url = "http://127.0.0.1:%d/?k=%s" % (httpd.server_address[1], api.KEY)
    webview.settings["ALLOW_DOWNLOADS"] = True                 # 匯出的 CSV 存到「下載」資料夾
    win = webview.create_window(APP_NAME, url, width=1280, height=860, min_size=(960, 620),
                                background_color="#f4f7f6", text_select=True)

    def on_closed():
        httpd.shutdown()
        api.stop_database()

    win.events.closed += on_closed
    webview.start(gui="edgechromium" if os.name == "nt" else None, private_mode=False,
                  storage_path=os.path.join(data_dir(), "webview"))
    api.stop_database()
    os._exit(0)


if __name__ == "__main__":
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    if _arg("web"):
        run_web()
    elif _arg("background"):
        run_background(_arg("parent"))
    else:
        run_desktop()

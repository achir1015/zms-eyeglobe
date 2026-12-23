"""打包「資料助秘眼動查詢遊戲管理伺服器」→ server/dist/ZMSGlobeServer（PyInstaller onedir＋內附 MariaDB）。

資料助秘眼動查詢遊戲的 Windows 安裝程式會把這個資料夾裝到 {app}\\server，
電腦版開啟時在背景自動帶起；也有獨立捷徑「眼動查詢管理伺服器」可開管理視窗。
用法：python server/tools/build_server.py
"""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))      # server/
sys.path.insert(0, HERE)
from vrs import APP_ID, APP_NAME, APP_VERSION, AUTHOR  # noqa: E402

ENV = dict(os.environ, PYTHONIOENCODING="utf-8", PYTHONUTF8="1")
ICON = os.path.join(os.path.dirname(HERE), "platform", "icon.ico")


def main():
    if not os.path.isfile(os.path.join(HERE, "mariadb", "bin", "mariadbd.exe")):
        raise SystemExit("缺少 server/mariadb（MariaDB 10.11 的 bin 與 share，可從其他資料助秘系統的 packaging/mariadb 複製）")
    build = os.path.join(HERE, "build")
    os.makedirs(build, exist_ok=True)
    v = (APP_VERSION.split(".") + ["0"] * 4)[:4]
    nums = ", ".join(v)
    with open(os.path.join(build, "version.txt"), "w", encoding="utf-8") as f:
        f.write(f"""VSVersionInfo(ffi=FixedFileInfo(filevers=({nums}), prodvers=({nums})),
  kids=[StringFileInfo([StringTable('040404B0', [StringStruct('CompanyName', '{AUTHOR}'),
  StringStruct('FileDescription', '{APP_NAME}'), StringStruct('FileVersion', '{APP_VERSION}'),
  StringStruct('ProductName', '{APP_NAME}'), StringStruct('ProductVersion', '{APP_VERSION}'),
  StringStruct('LegalCopyright', '© 2026 {AUTHOR}')])]), VarFileInfo([VarStruct('Translation', [1028, 1200])])])""")
    dist = os.path.join(HERE, "dist")
    shutil.rmtree(dist, ignore_errors=True)
    subprocess.run([sys.executable, "-m", "PyInstaller", os.path.join(HERE, "main.py"), "--noconfirm", "--clean",
                    "--onedir", "--windowed", "--name", APP_ID, "--icon", ICON, "--distpath", dist,
                    "--workpath", os.path.join(build, "pyi"), "--specpath", build,
                    "--version-file", os.path.join(build, "version.txt"),
                    "--add-data", os.path.join(HERE, "web") + ";web",
                    "--paths", HERE,
                    "--exclude-module", "tkinter", "--exclude-module", "test", "--exclude-module", "PIL",
                    "--exclude-module", "numpy", "--exclude-module", "matplotlib",
                    "--hidden-import", "pymysql", "--hidden-import", "segno", "--collect-all", "webview", "--collect-all", "clr_loader",
                    "--collect-all", "pythonnet"], cwd=HERE, check=True, env=ENV)
    out = os.path.join(dist, APP_ID)
    shutil.copytree(os.path.join(HERE, "mariadb"), os.path.join(out, "mariadb"))
    size = sum(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(out) for f in fs)
    print("完成：%s（%.1f MB）" % (out, size / 1e6))


if __name__ == "__main__":
    main()

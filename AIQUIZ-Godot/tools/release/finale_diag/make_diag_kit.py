"""結果発表の自動診断キットを作る（別の PC で、条件を変えながら自動で結果発表まで走らせる）。

第 2 弾（1.0.10〜）：原因（掲示板の LED のシェーダー）を直した版が別の PC で落ちないことと、直す前の描き方に
戻すとその PC でも落ちること（＝原因が同じこと）を確かめる。

    python tools/release/finale_diag/make_diag_kit.py

build/updates/ の windows.json とパッチ（make_patch.py が作り、verify_patch.py が確かめたもの）を読み、
build/TESTOPIA_diag_<版>/ と、その zip を作る。公開はしない：パッチは、キットが別の PC のゲームに手で入れ、
診断が終わったら元に戻す。

キットの中身：
  1_run_diag.bat   ダブルクリックで始める（自動の確認）
  2_manual_play.bat  直した版で、いつものように手で遊んで確かめる
  run_diag.ps1     条件を変えてゲームを順に起動し、結果と記録を集める（このフォルダの run_diag.ps1 の写し）
  kit.json         パッチの情報と、試す条件の一覧（下の RUNS）
  patch_<版>_<sha256 の頭 8 文字>.pck
  README_JP.txt

ゲーム側のしくみは scripts/core/finale_selftest.gd（自動で進める）と scripts/core/finale_safety.gd（条件の切り替え）。
"""
import hashlib
import json
import os
import shutil
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))

SPARK = "--finale_firework=spark"
BOTH_OUT = "--selftest_scenario=both_out"   # 2 人とも早めに脱落して、P1 が少ない得点で勝つ（焼き込みの「勝者へ寄る」カメラ）
MAXIMIZED = "--selftest_window=max"
# 掲示板の「絵の細かさ」の 0 段目と 1 段目の境目を、結果発表の 3 秒目から掲示板に乗せ続ける（落ちる引き金そのもの）。
BOUNDARY = "led_pin:1.0@3.0"
# 掲示板の LED を、1.0.9 までの描き方に戻す（対照実験。境目で GPU が止まって落ちるのが正しい結果）。
OLD_SHADER = "led_old"


def run(label, title, args, expect="pass", winner=None, driver="", when="", timeout=0):
    entry = {"label": label, "title": title, "args": args, "expect": expect, "driver": driver, "when": when, "timeout": timeout}
    if winner is not None:
        entry["expect_winner"] = winner   # 勝者が違う回は、筋書きどおりに進まなかったとして、やり直す
    return entry


# 試す条件。上から順に走らせる。expect は、その回に期待する結果（pass＝落ちない、crash＝落ちる）。
RUNS = [
    run("01_fixed_max", "直した版：最大化のウィンドウ・2 人とも脱落（手で遊ぶと落ちていた条件）", [BOTH_OUT, MAXIMIZED], winner=1),
    # 境目を直接作る 2 回は、カメラの動きに関係なく境目ができるので、勝者は問わない。
    run("02_fixed_boundary", "直した版：落ちる引き金（掲示板の絵の細かさの境目）を作り続ける",
        [BOTH_OUT, "--selftest_probe=" + BOUNDARY]),
    run("03_old_boundary", "【対照】直す前の描き方に戻して、同じ引き金を作る（落ちるのが正しい結果）",
        [BOTH_OUT, "--selftest_probe=%s,%s" % (OLD_SHADER, BOUNDARY)], expect="crash"),
    run("04_old_max", "【対照】直す前の描き方に戻して、最大化・2 人とも脱落（1.0.9 までと同じ。落ちるのが正しい結果）",
        [BOTH_OUT, MAXIMIZED, "--selftest_probe=" + OLD_SHADER], expect="crash", winner=1),
    run("05_fixed_max_again", "直した版：最大化・2 人とも脱落をもう一度", [BOTH_OUT, MAXIMIZED], winner=1),
    run("06_fixed_full_effects", "直した版：すべての演出をもとのまま（1.0.7 までと同じ演出）・最大化・2 人とも脱落",
        [BOTH_OUT, MAXIMIZED, "--finale_safety=0", SPARK], winner=1),
    run("07_fixed_fullscreen", "直した版：全画面・2 人とも脱落", [BOTH_OUT, "--selftest_window=full"], winner=1),
    run("08_fixed_goal", "直した版：ゴールで終わる試合（得点が高いときのカメラ）・最大化", [MAXIMIZED]),
]

# 手動の試験プレイ（2_manual_play.bat）：指定なし＝配る版と同じ条件で起動する。
MANUAL_ARGS = []
MANUAL_INTRO = [
    "これから、直した版のゲームがふつうに起動します。",
    "いつものやり方（ウィンドウの大きさも、いつもどおり）で 2 人プレイを遊んで、これまで落ちていた流れ",
    "（2 人とも早めに脱落して結果発表）を、何度か試してください。何試合遊んでもかまいません。",
]

BAT = r"""@echo off
setlocal
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0run_diag.ps1" %*
echo.
if not defined TESTOPIA_NO_PAUSE pause
endlocal
"""

BAT_MANUAL = BAT.replace('run_diag.ps1" %*', 'run_diag.ps1" -Manual %*')

README = """TESTOPIA 結果発表の確認キット 第 2 弾（テスト版 @VERSION@・まだ公開していない版）

2 人プレイの結果発表で固まって落ちる原因が分かり、直しました。このキットは、このノート PC で
  ・直した版が落ちないこと
  ・直す前の描き方に戻すと、この PC でも落ちること（＝原因がこの PC でも同じであること）
を確かめるためのものです。

■ 分かった原因
ゴールの観客席の上にある電光掲示板の描き方（シェーダー）に、GPU が止まってしまう書き方がありました。
結果発表でカメラが勝者へ寄っていく途中、画面に映る掲示板の大きさがちょうどある値をまたぐ瞬間に GPU が数秒止まり、
Windows がグラフィックドライバーを作り直して、ゲームが落ちていました。
またぐのは、ウィンドウが大きいとき（縦がおよそ 1300 ピクセル以上。最大化や全画面）で、勝った人の得点が低いとき
（2 人とも早く脱落したときなど）だけです。花火や幽霊は関係ありませんでした。

■ 1. 自動の確認（@RUNS@ 回・全部で 15〜25 分ほど。人が操作する必要はありません）
1. この zip を、デスクトップなどに展開する（zip の中から直接は動かせません）。
2. ゲームを終了しておく。電源アダプターをつなぎ、ほかの重いアプリは閉じる。
3. 展開したフォルダの「1_run_diag.bat」をダブルクリックする。
   「Windows によって PC が保護されました」と出たら「詳細情報」→「実行」。
4. 終わるまで、マウスとキーボードに触らずに待つ。
   ゲームのウィンドウが開いて、自動で試合が進み、閉じる、をくり返します。
   ★ 3 回目と 4 回目は、わざと直す前の描き方に戻します。ここでゲームが固まって落ちるのが「正しい結果」です
     （画面が一瞬暗くなることがあります）。そのまま待ってください。
   ・うまく進まなかった回（起動の読み込みで止まった、自動の操作が筋書きから外れた）は、同じ条件を自動でやり直します。
5. 「記録をまとめました」と出たら、同じフォルダにできた「testopia_diag_results.zip」を送る。

■ 2. 手動の試験プレイ（自動の確認のあとで）
1. 「2_manual_play.bat」をダブルクリックする。直した版のゲームが、ふつうに起動します。
2. いつものやり方（ウィンドウの大きさも、いつもどおり）で 2 人プレイを遊び、これまで落ちていた流れ
   （2 人とも早めに脱落して結果発表）を、何度か試す。
3. ゲームを閉じると、黒いウィンドウが記録をまとめます。できた「testopia_manual_results.zip」を送る。

■ 途中でやめたいとき
黒いウィンドウで Ctrl+C を押します（ゲームのデータは元に戻ります）。
ウィンドウを閉じてしまった場合は、もう一度「1_run_diag.bat」を動かすと、最初に元へ戻します。

■ ゲームのデータについて
- 始める前に、設定・戦績などの写しを取り、終わったら元に戻します（確認中のプレイは記録に残りません）。
- 確認のあいだだけ、テスト版 @VERSION@ のパッチを入れます。終わったら、入っていたパッチに戻します。
- 自動の確認は通信をしません（問題はゲームに入っている問題バンクから出します）。
- ゲームが見つからないときは、TESTOPIA.exe の場所を聞かれます。ウィンドウに TESTOPIA.exe をドラッグ＆ドロップして Enter を押してください。

■ 自動の確認で試す条件
@LIST@
"""


def main():
    updates = os.path.join(ROOT, "build", "updates")
    with open(os.path.join(updates, "windows.json"), encoding="utf-8") as handle:
        manifest = json.load(handle)
    with open(os.path.join(ROOT, "build", ".update_verified.json"), encoding="utf-8") as handle:
        verified = json.load(handle)
    version = manifest["version"]
    patch = manifest["patch"]
    source = os.path.join(updates, patch["url"])
    digest = hashlib.sha256(open(source, "rb").read()).hexdigest()
    if digest != patch["sha256"] or os.path.getsize(source) != patch["size"]:
        sys.exit("パッチが windows.json と合いません。make_patch.py からやり直してください。")
    if verified.get("sha256") != digest or verified.get("version") != version:
        sys.exit("このパッチは verify_patch.py を通っていません。")

    # ゲームが自分でダウンロードしたときと同じ名前。
    file_name = "patch_%s_%s.pck" % (version, digest[:8])
    folder_name = "TESTOPIA_diag_%s" % version
    folder = os.path.join(ROOT, "build", folder_name)
    if os.path.isdir(folder):
        shutil.rmtree(folder)
    os.makedirs(folder)
    shutil.copy2(source, os.path.join(folder, file_name))
    shutil.copy2(os.path.join(HERE, "run_diag.ps1"), os.path.join(folder, "run_diag.ps1"))
    kit = {"version": version, "base": manifest["base"], "file": file_name, "size": patch["size"], "sha256": digest, "runs": RUNS,
           "manual_args": MANUAL_ARGS, "manual_intro": MANUAL_INTRO}
    with open(os.path.join(folder, "kit.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(kit, handle, ensure_ascii=False, indent=1)
    with open(os.path.join(folder, "1_run_diag.bat"), "w", encoding="ascii", newline="\r\n") as handle:
        handle.write(BAT)
    with open(os.path.join(folder, "2_manual_play.bat"), "w", encoding="ascii", newline="\r\n") as handle:
        handle.write(BAT_MANUAL)
    expectation = {"pass": "落ちないはず", "crash": "落ちるはず"}
    listing = "\n".join("%s  %s（%s）" % (entry["label"], entry["title"], expectation[entry["expect"]]) for entry in RUNS)
    text = README.replace("@VERSION@", version).replace("@RUNS@", str(len(RUNS))).replace("@LIST@", listing)
    with open(os.path.join(folder, "README_JP.txt"), "w", encoding="utf-8-sig", newline="\r\n") as handle:
        handle.write(text)

    zip_path = os.path.join(ROOT, "build", folder_name + ".zip")
    if os.path.exists(zip_path):
        os.remove(zip_path)
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as archive:
        for name in sorted(os.listdir(folder)):
            archive.write(os.path.join(folder, name), folder_name + "/" + name)
    print("folder:", folder)
    print("zip:", zip_path, os.path.getsize(zip_path))


if __name__ == "__main__":
    main()

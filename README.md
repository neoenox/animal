# どうぶつ談義 — Shorts 仕上げ・公開パイプライン

9:16 の分割クリップを、YouTube Shorts として出せる形に仕上げて公開するための作業リポジトリ。
企画・台本・生成プロンプトは外で作る（このリポジトリの担当外）。担当は **結合 → BGM → 仕上げ → アップロード** の4工程だけ。

## クイックスタート

```bash
# 結合 + BGM + アップロード（推奨）
./publish.sh out/今日.mp4 --bgm BGM.mp3 --title "サモエドと猫 #Shorts" clip1.mp4 clip2.mp4 clip3.mp4

# 仕上げだけ（まずこれで尺と音を確認する）
./publish.sh out/今日.mp4 --bgm BGM.mp3 --build-only clip1.mp4 clip2.mp4 clip3.mp4

# 既にある動画を上げるだけ
./upload_youtube.sh out/今日.mp4 --title "サモエドと猫 #Shorts"
```

`--desc` を省略すると既定のクレジット（魔王魂「パピー」）が入る。
公開範囲は `--privacy public|unlisted|private`（既定は public）。

## 前提

| 必要なもの | 備考 |
|---|---|
| ffmpeg / ffprobe | PATH に無ければ WinGet の既定位置を自動で探す |
| Node.js | `tools/` の補助スクリプト用 |
| bsk + ログイン済み Chrome | Studio 操作。チャンネルは **どうぶつ談義**（`authuser=4`） |
| BGM 音源 | リポジトリには置かない（毎回パスで渡す） |

## 出力の基準

| 項目 | 値 |
|---|---|
| 解像度 / fps | 1080×1920 / 24fps |
| 音声 | 48kHz ステレオ / AAC 192k |
| ラウドネス | -14 LUFS / TP -1.5 dBTP（BGM込み） |
| BGM | 台詞の約14dB下。開始1.5秒フェードイン、末尾1.7秒フェードアウト |
| 尺 | 15〜30秒。超えたら警告し「どの1本を外すと収まるか」を出す（自動では削らない） |

`build_shorts.sh` は最後に仕上がりを測り、-14±1 LUFS に入っていれば `検収: OK` を出す。

## 結合前のチェック

```bash
./tools/check_clips.sh clip1.mp4 clip2.mp4 ...
```

クリップごとに 尺 / 頭の無音 / 末尾の無音 / LUFS を出し、次の基準で警告する。

| 項目 | 基準 | 意味 |
|---|---|---|
| 頭の無音 | 0.5秒未満 | 冒頭で止まってもらえない（最大の離脱要因） |
| 末尾の無音 | 1.0秒未満 | 次のクリップへつながらない（間延び） |
| 尺 | 8秒±1.5秒 | テンポが崩れやすい |

`build_shorts.sh` は既定で、頭の無音が0.6秒以上あるクリップを0.25秒残して自動で切る（`--no-trim-head` で無効）。

## 字幕（任意）

`--sub` に SRT を渡すと焼き込む。

```bash
./publish.sh out/今日.mp4 --bgm BGM.mp3 --title "..." --sub subs.srt clip1.mp4 clip2.mp4 ...
```

- 1行20文字以内、表示は台詞の頭出しに合わせる（タイミングは SRT 側で指定）。
- 体裁は既定で Noto Sans JP / 64px / 太字 / 縁取り4 / 下から420px（YouTube の UI と重ならない位置）。
- `--sub-size 72` のようにサイズだけ変えられる。ASS を直接渡すこともできる。
- 位置が低い・高いと感じたら `tools/srt2ass.js` の MarginV（解像度は PlayRes 1080x1920）を調整する。

## 構成

```text
publish.sh          入口（ビルド + アップロード）
build_shorts.sh     連結・拡大・BGM・ラウドネス
upload_youtube.sh   Studio 操作（bsk）でアップロード〜公開
tools/file-server.js     動画をローカル配信
tools/bsk-file-inject.js ページ内 fetch + DataTransfer で添付
tools/vom.js             観測テキストから ref / URL を抜く
tools/check_clips.sh     結合前のチェック（頭の間・末尾の無音・尺）
tools/srt2ass.js         SRT -> ASS（1080x1920 前提）
out/                出力（git 管理外）
```

## アップロードの要点

- `bsk upload` は Google のページで `Not allowed` になるため、**ページ内 fetch + DataTransfer** で流し込む（`tools/bsk-file-inject.js`）。
- 「保存して終了」は**ドラフト**。公開設定タブまで進み、**「公開」ボタン**を押す。
- 同じ動画を二重に上げない。テストで始めた場合は中止し、ドラフトが残っていないか確認する。
- 公開後は URL を控え、HTTP 200 と再生可否を確認する。

詳しい手順と過去の公開物は `upload-procedure.md`、制作の分担と禁止事項は `AGENTS.md` を参照。

## つまずいたら

| 症状 | 対処 |
|---|---|
| `ffmpeg が見つからない` | PATH を確認。WinGet 版なら `%LOCALAPPDATA%\Microsoft\WinGet\Links` |
| 音声ストリームが無いと怒られる | そのクリップを音声付きで再生成する（映像だけでは連結できない） |
| 尺が30秒を超える | 表示された「案」から1本外す。勝手に削らない |
| Studio が別アカウントで開く | 右上から切り替え、または `--authuser` の番号を変える |

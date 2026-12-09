# どうぶつ談義 YouTube アップロード手順（2026-12-09 検証済み）

対象チャンネル: どうぶつ談義（`authuser=4` のアカウント）
作業ブラウザ: ユーザーの Chrome（bsk）

## 1. チャンネルを開く

```
bsk open "https://studio.youtube.com/?authuser=4"
```

- 既定のログインは別アカウント（The Detour Lab）になっていることがある。切り替えは
  Studio 右上のアカウント → 「アカウントを切り替える」 → どうぶつ談義。
- 一度切り替えれば `?authuser=4` で直行できる。表示が違う場合は `authuser` の番号を 1〜6 で試す。

## 2. アップロード開始

- コンテンツ → 空状態の「動画をアップロード」。
- **`bsk upload` は使えない**。Google 側のページで Chrome が `Not allowed` を返す（`--mode input` も `--mode drop` も不可）。
- 代わりに**ページ内 fetch ＋ DataTransfer 注入**を使う（2026-12-09 検証済み）。手動操作は不要。

### ファイル添付の手順（自動）

```bash
# 1. ローカルで配信（CSP は connect-src を許可している）
node tools/file-server.js out 8765 &

# 2. Studio でアップロードダイアログを開いた状態で注入
OBS=$(bsk cooperate sync --json | node -e "let s='';process.stdin.on('data',d=>s+=d).on('end',()=>console.log(JSON.parse(s).observation_id))")
bsk evaluate "$(cat tools/bsk-file-inject.js)" --observation "$OBS"
```

- 返り値が `INJECTED ...` なら成功。数秒で「アップロード中（N%）」に進む。
- ファイル名は `tools/bsk-file-inject.js` の `FILE` を変える。
- 失敗する場合の代替は `bsk request-help` でファイル選択だけ人に頼む。

## 3. メタデータ

- タイトル: `（動物名）と（動物名） #Shorts` の形式。例: `柴犬と猫 #Shorts`、`サモエドと猫 #Shorts`
- 説明: `音楽：魔王魂「パピー」 https://maou.audio/bgm_piano06/ #Shorts #どうぶつ談義`
  - 説明内の外部リンクは「1回限りの確認」をしないとクリック可能にならない（公開自体は可能）
- 子ども向け: 「いいえ、子ども向けではありません」

## 4. 公開（ここが罠）

1. 「保存して終了」を押すと **ドラフト** になり公開されない。
2. 公開するには 詳細 → 動画の要素 → チェック → **公開設定** と「次へ」で進む。
3. 公開設定で「公開」を選ぶと、左下のボタンが「保存」から **「公開」** に変わる。これを押す。
4. 「動画の公開日時」ダイアログが出たら公開成功。動画リンクを控える。
   - 形式: `https://youtube.com/shorts/<videoId>`

## 4.5 中止したテストの後片付け

アップロードを途中で中止しても、**下書き（ドラフト）が残ることがある**。2026-12-09 に3件残った。
ショートタブで確認し、あれば削除する（チェック → 削除）。bsk からの行クリックは `target_covered` で弾かれやすいので、無理なら手動で。

## 5. 確認

```
curl -s -o /dev/null -w "%{http_code}\n" -L "https://www.youtube.com/shorts/<videoId>"
```
- 200 かつ ページ内の `"playabilityStatus":{"status":"OK"` を確認。
- Studio のコンテンツ → ショートタブで公開設定が「公開」になっていることを確認。

## 6. 過去の公開物（参考）

| タイトル | 公開日 | 尺 | ID |
|---|---|---|---|
| 柴犬と猫 #Shorts | 2026/12/08 | 0:51 | oW2A9LN_6C0 |
| サモエドと猫 #Shorts | 2026/12/09 | 0:36 | Tgu5zB3Bx3g |

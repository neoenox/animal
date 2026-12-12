# Google Flow（Omni 1.2 Flash）プロンプト作成ルール

2026-12-10 受領。動画生成プロンプトを作るときはこの形式を厳守する。
実生成と検証から確立されたノウハウ（ユーザー提供）。

## 1. 生成モデル・出力設定の固定仕様

- **使用モデル:** Omni 1.2 Flash
- **生成解像度:** **360p（360×640）で生成**し、**1080×1920 へは編集工程でアップコンバート**する（ネイティブ生成解像度として明記する）
- **アスペクト比:** 9:16（縦型）
- **音声参照の制約:** 素材参照時は「1クリップにつき単一話者の声参照のみ」を前提に設計する。

## 2. 映像破綻・口パク誤作動を防ぐ絶対ルール（最重要）

1. **1クリップ＝1話者（単体アップ）の徹底**
   - 2匹以上を同時に映すと、話していない側の口まで動く「口パク混線」が必ず発生する。
   - 掛け合いは話者ごとのアップ（バストアップ〜顔のクローズアップ）の切り返しで構成し、必ず
     `Only [Character Name] is in frame. Never show both animals in the same frame.` を書く。
2. **基準画像の「口閉じ（mouth closed）」指定**
   - Ingredients 用の基準画像は必ず `mouth closed`。口が開いた画像を基準にすると無音時も口が開きっぱなしになる。
3. **2キャラ同時生成＋トリミングで環境を統一**
   - 基準画像は**9:8 の1枚に2キャラを左右に並べて同時生成**し、左半分・右半分を切り出して9:16として登録する。
     照明・背景色・家具の質感が100%一致する。
   - **幾何の注意**: 16:9 を左右半分に割ると 8:9 になり 9:16 にならない。9:16 を2枚並べた比率は 9:8（例: 1152×1024 → 各 576×1024）。16:9 で生成された場合は、各半分を中央の 9:16 で切り抜いて横を捨てる。
4. **冒頭の余計な鳴き声（SE）の防止**
   - 動物はセリフ直前に「ミャー」「ピー」等を生成しやすい。口パク制御欄に
     `Silent start without extra animal noises / meowing / screeches.` を必ず明記する。
5. **体の変形・すり抜け回避**
   - 複雑な接触・食事動作は避け、「座ったままの首・耳・眉の動き」「伏せへの移行（カメラチルト追従）」
     「目を閉じて寝る」など破綻しにくい動作を中心にする。

## 3. 尺・テンポ・台本設計のノウハウ

1. **最適尺と文字数管理**
   - ストーリー・コント型の最適尺は **30〜40秒（全5カット、1カット6〜8秒）**。
   - AIはセリフの前後に約0.5〜1秒の無音を自動生成するため、**1カットのセリフは15〜28文字（音読4〜5秒）**に抑える。
2. **音声用台本（かな）と字幕用台本（漢字）の完全分離**
   - `Japanese Line:` に漢字を入れると誤読・不自然なイントネーションになる。
     **音声用はひらがな・カタカナ（発音通り＋読点・感嘆符で間を制御）**、字幕用は別表で漢字。
3. **マンネリ防止の構図バリエーション**
   - 「ボケ→正論→屁理屈」の単一パターンに偏らず、「立場逆転（尋問風）」「体格差・職業パロディ」
     「価値観のズレ」など毎回異なる会話構造にする。

## 4. 出力テンプレート（厳守）

```text
[Format & Style]
Photorealistic vertical video, 9:16 vertical, 360p native generation resolution (360x640, Model: Omni 1.2 Flash); final delivery is 1080x1920 after upscale in edit, [Duration] seconds duration, cinematic live-action animal comedy short. Detailed fur/feather texture, authentic animal anatomy, [Lighting details], shallow depth of field.

[Reference Materials]
- Character Reference: [Character Name & exact physical traits].
- Voice Reference: [Single speaker voice profile: gender, age, pitch, tone].

[Environment & Lighting]
[Consistent room/setting description and lighting across all cuts].

[Subject & Action]
[Framing: Medium close-up / Tight close-up] of [Character Name]. Only [Character Name] is in frame. [Specific posture, facial expression, and natural micro-movements].

[Dialogue & Voice]
Speaker: [Character Name] ([vocal tone and emotion]).
Japanese Line: "[ひらがな・カタカナのみのセリフ]"

[Lip-Sync & Motion Control]
Natural [animal species] jaw/beak/muzzle movement strictly synchronized with the Japanese dialogue. Silent start without extra animal noises. [End-of-clip expression/mouth closure].

[Camera & Prohibitions]
[Camera angle and movement]. No text, no subtitles, no captions, no watermarks, no logos, no anime or 3D cartoon style, no other animals in frame.
```

## 5. このリポジトリの工程との接続

- 生成側の出力は **360p（360×640）/ 9:16 / 1カット1話者**。こちらの `build_shorts.sh` が 1080×1920 へ拡大し、BGMとラウドネスを整える。
- 1カット1話者なので、**カットの切り替わり＝話者の切り替わり**。結合順は台本の会話順そのまま。
- 1カットあたりの無音（前後0.5〜1秒）は、`build_shorts.sh` の頭・末尾トリム（頭0.6秒以上／末尾1.0秒以上）で詰める。

## 6. 採用した方式（2026-12-12 決定）

**基準画像（Ingredients）を使わず、5カットを1つのプロンプトにまとめて一括生成する。**

理由:
- 画像モデル（Nano Banana 3）は **9:8 非対応**（16:9 / 1:1 のみ）。9:16 を2枚並べる比率が作れない
- 16:9 を左右に割ると 8:9 になり 9:16 にならない。切り抜きの手間も増える
- 画像工程を挟むと、指示が二重になり、ズレの原因も増える

書き方の必須事項:
1. **解像度を数字で書く** — 動画: `360x640`（9:16・360p ネイティブ）／納品: `1080x1920`（拡大は編集）
2. 各カットの末尾に `Output 9:16 vertical at 360x640, N seconds.` を置く
3. 個体の一貫性は文章で担保する — 共通セクションに外見を書き、各カットに `same individual as CUT 1`（柴犬）/ `as CUT 2`（猫）
4. `Only [話者] is in frame. Never show both animals in the same frame.` を毎カット入れる
5. 舞台と光は共通セクションに1回だけ書き、`5カットすべて同一` と明記する
6. 冒頭の鳴き声禁止・字幕禁止・1カット1ショットを共通セクションに置く

実例: `episode-05-one-prompt.txt`（柴犬と猫・5カット36秒）

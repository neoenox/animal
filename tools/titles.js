#!/usr/bin/env node
// YouTube のチャンネルページHTML（/shorts）から動画タイトルを抜く。
//   curl -sL "https://www.youtube.com/channel/<ID>/shorts" | node tools/titles.js
//
// 重複アップロード防止に使う。取得できなければ exit 1。
let s = '';
process.stdin.on('data', (d) => (s += d)).on('end', () => {
  const raw = [...s.matchAll(/"accessibilityText":"([^"]{1,140}?)","onTap"/g)].map((m) => m[1]);
  const titles = [...new Set(raw.map((x) => x.split(', ')[0]))];
  if (!titles.length) process.exit(1);
  console.log(titles.join('\n'));
});

#!/usr/bin/env node
// build_shorts.sh --emit-cuts の出力（index,start,dur）と、1行1セリフのテキストから SRT を作る。
//   node tools/cuts2srt.js cuts.csv lines.txt > subs.srt
//
// 各カットの字幕は「カット開始 + 0.25秒」から「カット終了 - 0.35秒」まで。
// 頭の無音トリム後もズレないよう、実尺（start/dur）から直接計算する。
import { readFileSync } from 'node:fs';

const [, , cutsFile, linesFile, padHeadArg, padTailArg] = process.argv;
if (!cutsFile || !linesFile) {
  console.error('usage: node tools/cuts2srt.js <cuts.csv> <lines.txt> [padHead=0.25] [padTail=0.35]');
  process.exit(2);
}
const padHead = Number(padHeadArg || 0.25);
const padTail = Number(padTailArg || 0.35);

const cuts = readFileSync(cutsFile, 'utf8')
  .split(/\r?\n/)
  .filter(Boolean)
  .map((l) => {
    const [idx, start, dur] = l.split(',');
    return { idx: Number(idx), start: Number(start), dur: Number(dur) };
  })
  .sort((a, b) => a.idx - b.idx);

const lines = readFileSync(linesFile, 'utf8')
  .split(/\r?\n/)
  .map((l) => l.trim())
  .filter(Boolean);

if (cuts.length !== lines.length) {
  console.error(`カット数(${cuts.length})とセリフ数(${lines.length})が一致しない`);
  process.exit(1);
}

const ts = (sec) => {
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  const s = Math.floor(sec % 60);
  const ms = Math.round((sec - Math.floor(sec)) * 1000);
  const p = (n, w = 2) => String(n).padStart(w, '0');
  return `${p(h)}:${p(m)}:${p(s)},${p(ms, 3)}`;
};

let out = '';
cuts.forEach((c, i) => {
  const from = c.start + padHead;
  const to = c.start + c.dur - padTail;
  if (to <= from) return;
  out += `${i + 1}\n${ts(from)} --> ${ts(to)}\n${lines[i]}\n\n`;
});
process.stdout.write(out);

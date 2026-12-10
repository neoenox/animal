#!/usr/bin/env node
// SRT を 1080x1920 前提の ASS に変換する。
//   node tools/srt2ass.js subs.srt [fontSize] > subs.ass
//
// ffmpeg の subtitles フィルタは既定 PlayResY=288 で描画するため、
// MarginV や FontSize が実ピクセルにならず、縦型では字幕が画面外に出る。
// PlayRes を 1080x1920 に固定した ASS を作って ass フィルタで焼く。
import { readFileSync } from 'node:fs';

const [, , src, sizeArg] = process.argv;
if (!src) {
  console.error('usage: node tools/srt2ass.js <file.srt> [fontSize]');
  process.exit(2);
}
const fontSize = Number(sizeArg || 64);
// 冒頭の1件だけ大きく出す（音声オフ視聴の離脱対策、Ask Studio 2026-12-10）
const firstScale = Number(process.env.SUB_FIRST_SCALE || 1.25);

const toAss = (t) => {
  const m = t.trim().match(/^(\d+):(\d{2}):(\d{2})[,.](\d{1,3})$/);
  if (!m) throw new Error('bad timestamp: ' + t);
  const cs = String(Math.round(Number('0.' + (m[4] + '00').slice(0, 3)) * 100)).padStart(2, '0');
  return `${Number(m[1])}:${m[2]}:${m[3]}.${cs}`;
};

const text = readFileSync(src, 'utf8').replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
const events = [];
for (const block of text.split(/\n{2,}/)) {
  const lines = block.split('\n').filter((l) => l.trim() !== '');
  const i = lines.findIndex((l) => l.includes('-->'));
  if (i < 0) continue;
  const [from, to] = lines[i].split('-->').map((s) => s.trim().split(/\s+/)[0]);
  const body = lines
    .slice(i + 1)
    .join('\n')
    .replace(/<\/?[a-z][^>]*>/gi, '') // <i> などの簡易タグは落とす
    .replace(/\{/g, '(')
    .replace(/\}/g, ')')
    .replace(/\n/g, '\\N');
  if (!body.trim()) continue;
  const prefix = events.length === 0 && firstScale > 1 ? `{\\fs${Math.round(fontSize * firstScale)}}` : '';
  events.push(`Dialogue: 0,${toAss(from)},${toAss(to)},Default,,0,0,0,,${prefix}${body.trim()}`);
}

const header = `[Script Info]
ScriptType: v4.00+
PlayResX: 1080
PlayResY: 1920
WrapStyle: 0
ScaledBorderAndShadow: yes

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,Noto Sans JP,${fontSize},&H00FFFFFF,&H000000FF,&H00000000,&H64000000,-1,0,0,0,100,100,0,0,1,4,1,2,96,96,420,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
`;

process.stdout.write(header + events.join('\n') + (events.length ? '\n' : ''));

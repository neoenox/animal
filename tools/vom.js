// VOM(bsk observe --json) から情報を取り出す小さな道具。
//   node tools/vom.js <file.json> ref  "button \"次へ\""   -> @e12
//   node tools/vom.js <file.json> has  "textbox \"タイトル"
//   node tools/vom.js <file.json> url                      -> /shorts/xxxx の URL
//   node tools/vom.js <file.json> chip                     -> 公開状態のチップ文字列
const fs = require('fs');
const [file, cmd, arg] = process.argv.slice(2);
let text = '';
try {
  const j = JSON.parse(fs.readFileSync(file, 'utf8'));
  text = j.text || '';
} catch {
  text = fs.readFileSync(file, 'utf8');
}
const lines = text.split(/\r?\n/);

switch (cmd) {
  case 'ref': {
    const re = new RegExp(arg);
    const hit = lines.find((l) => re.test(l) && /@e\d+/.test(l));
    const m = hit && hit.match(/@(e\d+)/);
    if (m) console.log('@' + m[1]);
    else process.exit(1);
    break;
  }
  case 'has': {
    process.exit(new RegExp(arg).test(text) ? 0 : 1);
    break;
  }
  case 'url': {
    const m = text.match(/https:\/\/[^\s"]*youtube\.com\/shorts\/[\w-]{11}/);
    if (m) console.log(m[0].split('?')[0]);
    else process.exit(1);
    break;
  }
  case 'channel': {
    const m = text.match(/navigation "チャンネル ([^"]+)/);
    console.log(m ? m[1].replace(/(\s*•)+\s*$/, '') : '');
    break;
  }
  case 'titles': {
    const out = [...text.matchAll(/cell "([^"]{1,120}) を選択"/g)].map((m) => m[1]);
    console.log([...new Set(out)].join('\n'));
    break;
  }
  case 'chip': {
    const m = text.match(/([^\n"]{0,40})として保存済み/) || text.match(/公開日: ?(\d{4}\/\d{2}\/\d{2})/);
    console.log(m ? m[0].trim().slice(0, 80) : '-');
    break;
  }
  default:
    console.log(text);
}

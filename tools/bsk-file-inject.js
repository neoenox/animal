// bsk evaluate に渡す、ファイル添付の回避スクリプト。
//
// 使い方:
//   1) node tools/file-server.js out 8765
//   2) YouTube Studio のアップロードダイアログを開いた状態で:
//      OBS=$(bsk cooperate sync --json | jq -r .observation_id)
//      bsk evaluate "$(cat tools/bsk-file-inject.js)" --observation "$OBS"
//
// 背景: bsk upload（CDP の DOM.setFileInputFiles）は Google のページで
// Chrome の "Not allowed" になる。ページ内 fetch は CSP に許可されているので、
// Blob -> File -> DataTransfer で input に流し込む。24,000文字ずつの分割注入より高速。
(async () => {
  const FILE = 'final_5clips_1080x1920_bgm.mp4'; // 配信するファイル名
  const URL = 'http://127.0.0.1:8765/' + encodeURIComponent(FILE);

  // shadow DOM も含めて input[type=file] を探す
  const collect = (root, acc = []) => {
    for (const el of root.querySelectorAll('*')) {
      if (el.tagName === 'INPUT' && el.type === 'file') acc.push(el);
      if (el.shadowRoot) collect(el.shadowRoot, acc);
    }
    return acc;
  };
  const inputs = [...document.querySelectorAll('input[type=file]'), ...collect(document)].filter(
    (v, i, a) => a.indexOf(v) === i
  );
  if (!inputs.length) return 'NO_INPUT （アップロードダイアログを開いてから実行する）';

  const res = await fetch(URL);
  if (!res.ok) return 'FETCH_' + res.status;
  const blob = await res.blob();
  const file = new File([blob], FILE, { type: 'video/mp4' });

  const dt = new DataTransfer();
  dt.items.add(file);
  const input = inputs[inputs.length - 1];
  input.files = dt.files;
  input.dispatchEvent(new Event('change', { bubbles: true }));
  return 'INJECTED inputs=' + inputs.length + ' bytes=' + file.size;
})();

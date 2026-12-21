// 공용 뷰어 스크립트. 네이티브는 window.mdview.* 를 호출하고,
// 결과는 postToNative(type, payload)로 돌려받는다(iOS: webkit.messageHandlers.mdview, Android: MdviewBridge).
(function () {
  'use strict';
  var doc = document.getElementById('doc');

  function postToNative(type, payload) {
    var msg = JSON.stringify({ type: type, payload: payload });
    try {
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.mdview) {
        window.webkit.messageHandlers.mdview.postMessage(msg);
      } else if (window.chrome && window.chrome.webview) {
        window.chrome.webview.postMessage(msg); // Windows WebView2
      } else if (window.MdviewBridge) {
        window.MdviewBridge.postMessage(msg);
      }
    } catch (e) { /* 브라우저 미리보기에서는 무시 */ }
  }

  // 1) 표: 가로 스크롤 래퍼 + 전체화면 버튼
  var tables = doc.querySelectorAll('table');
  var modal = document.getElementById('table-modal');
  var modalBody = document.getElementById('table-modal-body');
  for (var i = 0; i < tables.length; i++) {
    var t = tables[i];
    if (t.parentNode.classList && t.parentNode.classList.contains('tbl-scroll')) continue;
    var wrap = document.createElement('div'); wrap.className = 'tbl';
    var scroll = document.createElement('div'); scroll.className = 'tbl-scroll';
    var btn = document.createElement('button'); btn.className = 'tbl-expand';
    btn.type = 'button'; btn.setAttribute('aria-label', '표 크게 보기'); btn.textContent = '⤢';
    t.parentNode.insertBefore(wrap, t);
    scroll.appendChild(t); wrap.appendChild(scroll); wrap.appendChild(btn);
    btn.addEventListener('click', (function (table) {
      return function () {
        modalBody.innerHTML = '';
        modalBody.appendChild(table.cloneNode(true));
        modal.hidden = false;
        postToNative('modal', true);
      };
    })(t));
  }
  function closeTable() { modal.hidden = true; modalBody.innerHTML = ''; postToNative('modal', false); }
  document.getElementById('table-close').addEventListener('click', closeTable);

  // 2) 이미지: 지연 로딩 + 탭하면 확대
  var imgModal = document.getElementById('img-modal');
  var imgModalImg = document.getElementById('img-modal-img');
  var imgs = doc.querySelectorAll('img');
  for (var j = 0; j < imgs.length; j++) {
    var im = imgs[j];
    if (j > 2) im.loading = 'lazy';
    im.decoding = 'async';
    im.addEventListener('click', function (e) {
      imgModalImg.src = e.currentTarget.src; imgModal.hidden = false; postToNative('modal', true);
    });
  }
  function closeImg() { imgModal.hidden = true; imgModalImg.removeAttribute('src'); postToNative('modal', false); }
  imgModal.addEventListener('click', closeImg);

  // 3) 목차: 제목에 id 부여
  var heads = doc.querySelectorAll('h1,h2,h3,h4,h5,h6');
  var toc = [], used = {};
  for (var k = 0; k < heads.length; k++) {
    var h = heads[k];
    var base = (h.textContent || '').trim().toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '-').replace(/^-|-$/g, '') || 'section';
    var id = base, n = 1;
    while (used[id]) id = base + '-' + (n++);
    used[id] = true; h.id = id;
    toc.push({ level: +h.tagName[1], text: h.textContent.trim(), id: id });
  }

  // 4) 링크: 문서 내 앵커는 스크롤, 외부 링크는 네이티브에 넘김
  doc.addEventListener('click', function (e) {
    var a = e.target.closest && e.target.closest('a[href]');
    if (!a) return;
    var href = a.getAttribute('href');
    e.preventDefault();
    if (href.charAt(0) === '#') {
      var target = document.getElementById(decodeURIComponent(href.slice(1)));
      if (target) target.scrollIntoView();
    } else {
      postToNative('link', href);
    }
  });

  // 5) 문서 내 검색
  var hits = [], cur = -1;
  function clearHits() {
    for (var x = 0; x < hits.length; x++) {
      var m = hits[x], p = m.parentNode;
      if (!p) continue;
      p.replaceChild(document.createTextNode(m.textContent), m); p.normalize();
    }
    hits = []; cur = -1;
  }
  // 소문자 변환은 길이가 바뀔 수 있다('İ' → 'i̇'). 그래서 소문자 문자열의 각 위치가
  // 원문 몇 번째 글자에서 왔는지 표를 만들어, 찾은 위치를 원문 위치로 되돌린다.
  function lowerWithMap(s) {
    var out = '', map = [];
    for (var i = 0; i < s.length;) {
      var cp = s.codePointAt(i), w = cp > 0xffff ? 2 : 1;
      var low = String.fromCodePoint(cp).toLowerCase();
      for (var u = 0; u < low.length; u++) map.push(i);
      out += low; i += w;
    }
    map.push(s.length);
    return { text: out, map: map };
  }
  function find(q) {
    clearHits();
    if (!q) return 0;
    var needle = q.toLowerCase();
    var walker = document.createTreeWalker(doc, NodeFilter.SHOW_TEXT, null);
    var jobs = [], node;
    while ((node = walker.nextNode())) {
      var lm = lowerWithMap(node.nodeValue), ranges = [], from = 0, at;
      while ((at = lm.text.indexOf(needle, from)) >= 0) {
        var start = lm.map[at], endIdx = at + needle.length;
        // 끝 위치: 매치 마지막 단위가 속한 원문 글자의 다음 글자 시작
        var end = endIdx < lm.map.length - 1 ? lm.map[endIdx] : node.nodeValue.length;
        if (end <= start) end = start + 1;
        ranges.push([start, end]);
        from = endIdx;
      }
      if (ranges.length) jobs.push({ node: node, ranges: ranges });
    }
    for (var y = 0; y < jobs.length; y++) {
      var job = jobs[y], marks = [];
      // 뒤에서부터 잘라야 앞쪽 위치가 변하지 않는다
      for (var r = job.ranges.length - 1; r >= 0; r--) {
        var tn = job.node, s = job.ranges[r][0], e = job.ranges[r][1];
        if (e > tn.nodeValue.length) continue;
        tn.splitText(e);
        var hit = tn.splitText(s);
        var mark = document.createElement('mark'); mark.className = 'hit';
        hit.parentNode.replaceChild(mark, hit); mark.appendChild(hit);
        marks.unshift(mark);
      }
      hits.push.apply(hits, marks);
    }
    if (hits.length) step(1);
    return hits.length;
  }
  function step(dir) {
    if (!hits.length) return -1;
    if (cur >= 0) hits[cur].classList.remove('cur');
    cur = (cur + dir + hits.length) % hits.length;
    hits[cur].classList.add('cur');
    hits[cur].scrollIntoView({ block: 'center' });
    return cur;
  }

  window.mdview = {
    toc: function () { return JSON.stringify(toc); },
    scrollTo: function (id) { var el = document.getElementById(id); if (el) el.scrollIntoView(); },
    setFontSize: function (px) { document.documentElement.style.setProperty('--fs', px + 'px'); },
    setTheme: function (t) { document.documentElement.className = t === 'light' || t === 'dark' ? 'theme-' + t : ''; },
    find: find, findNext: function () { return step(1); }, findPrev: function () { return step(-1); }, clearFind: clearHits,
    // 뒤로가기: 열린 모달이 있으면 닫고 true
    back: function () {
      if (!modal.hidden) { closeTable(); return true; }
      if (!imgModal.hidden) { closeImg(); return true; }
      return false;
    },
    scrollRatio: function () { var m = document.documentElement.scrollHeight - innerHeight; return m > 0 ? scrollY / m : 0; },
    restoreScroll: function (r) { scrollTo(0, r * (document.documentElement.scrollHeight - innerHeight)); }
  };
  postToNative('ready', { toc: toc.length, tables: tables.length, images: imgs.length });
})();

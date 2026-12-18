/*
 * ReadiumOC navigator script, injected at document end in every resource of the
 * publication loaded by RDEPUBNavigatorViewController.
 *
 * Native → JS: window.readium.*
 * JS → native: window.webkit.messageHandlers.readium.postMessage({ type: ..., ... })
 */
(function () {
  'use strict';

  if (window.readium && window.readium.__initialized) {
    return;
  }

  var OPS_NS = 'http://www.idpf.org/2007/ops';
  var FONT_FAMILIES = {
    'serif': '"Songti SC", "STSong", "Times New Roman", serif',
    'sans-serif': '"PingFang SC", -apple-system, "Helvetica Neue", sans-serif',
    'kaiti': '"Kaiti SC", "STKaiti", serif',
    'monospace': 'Menlo, Courier, monospace'
  };

  var config = window.__readiumConfig || {};
  var root = document.documentElement;
  var isFixed = config.layout === 'fixed';
  var prefs = config.preferences || {};
  var fixedSize = null;
  var isReady = false;
  var lastProgression = 0;
  var reportTimer = null;

  function post(message) {
    try {
      window.webkit.messageHandlers.readium.postMessage(message);
    } catch (e) {
      /* Not running in the navigator. */
    }
  }

  function log() {
    post({ type: 'log', message: Array.prototype.slice.call(arguments).join(' ') });
  }

  window.addEventListener('error', function (event) {
    log('JS error:', event.message, event.filename + ':' + event.lineno);
  });

  // ---------------------------------------------------------------------------
  // Setup

  function head() {
    return document.head || document.getElementsByTagName('head')[0] || root;
  }

  function parseViewport(content) {
    var size = {};
    (content || '').split(/[,;]/).forEach(function (part) {
      var pair = part.split('=');
      if (pair.length !== 2) {
        return;
      }
      var key = pair[0].trim().toLowerCase();
      var value = parseFloat(pair[1]);
      if ((key === 'width' || key === 'height') && !isNaN(value) && value > 0) {
        size[key] = value;
      }
    });
    return size.width && size.height ? size : null;
  }

  function setupViewport() {
    var meta = document.querySelector('meta[name="viewport"]');
    if (meta) {
      fixedSize = parseViewport(meta.getAttribute('content'));
    } else {
      meta = document.createElement('meta');
      meta.setAttribute('name', 'viewport');
      head().appendChild(meta);
    }
    meta.setAttribute('content', 'width=device-width, height=device-height, initial-scale=1.0, maximum-scale=1.0, minimum-scale=1.0, user-scalable=no');
  }

  function setupStyles() {
    if (!config.css || document.getElementById('readium-navigator-css')) {
      return;
    }
    var style = document.createElement('style');
    style.setAttribute('id', 'readium-navigator-css');
    style.appendChild(document.createTextNode(config.css));
    head().appendChild(style);
  }

  // ---------------------------------------------------------------------------
  // Preferences & layout

  function isScroll() {
    return !isFixed && !!prefs.scroll;
  }

  function applyPreferences(newPrefs) {
    prefs = newPrefs || {};
    var scroll = isScroll();
    root.classList.toggle('rd-fixed', isFixed);
    root.classList.toggle('rd-reflowable', !isFixed);
    root.classList.toggle('rd-paginated', !isFixed && !scroll);
    root.classList.toggle('rd-scroll', scroll);

    var theme = isFixed ? 'light' : (prefs.theme || 'light');
    ['light', 'sepia', 'dark'].forEach(function (name) {
      root.classList.toggle('rd-theme-' + name, theme === name);
    });

    var userStyles = prefs.publisherStyles === false;
    var family = prefs.fontFamily ? (FONT_FAMILIES[prefs.fontFamily] || ('"' + prefs.fontFamily + '"')) : null;
    root.classList.toggle('rd-font-family', !isFixed && !!family);
    root.style.setProperty('--rd-font-family', family || 'inherit');
    root.classList.toggle('rd-line-height', !isFixed && userStyles && prefs.lineHeight > 0);
    root.style.setProperty('--rd-line-height', prefs.lineHeight > 0 ? String(prefs.lineHeight) : 'normal');
    root.classList.toggle('rd-text-align', !isFixed && userStyles && !!prefs.textAlign);
    root.style.setProperty('--rd-text-align', prefs.textAlign || 'start');
    root.style.setProperty('--rd-font-size', Math.round((prefs.fontSize || 1) * 100) + '%');
    var margins = prefs.pageMargins == null ? 1 : prefs.pageMargins;
    root.style.setProperty('--rd-margin', Math.round(20 * margins) + 'px');
    root.style.setProperty('--rd-margin-v', Math.round(16 + 8 * margins) + 'px');
    root.style.setProperty('--rd-bg', prefs.backgroundColor || '#ffffff');
    root.style.setProperty('--rd-fg', prefs.textColor || '#121212');

    if (isFixed) {
      layoutFixed();
    }
  }

  function layoutFixed() {
    var body = document.body;
    if (!body) {
      return;
    }
    var size = fixedSize || { width: Math.max(body.scrollWidth, 1), height: Math.max(body.scrollHeight, 1) };
    var width = window.innerWidth;
    var height = window.innerHeight;
    var scale = Math.min(width / size.width, height / size.height);
    var dx = (width - size.width * scale) / 2;
    var dy = (height - size.height * scale) / 2;
    body.style.width = size.width + 'px';
    body.style.height = size.height + 'px';
    body.style.transform = 'translate(' + dx + 'px, ' + dy + 'px) scale(' + scale + ')';
  }

  // ---------------------------------------------------------------------------
  // Pagination & scrolling

  function scroller() {
    return document.scrollingElement || root;
  }

  function isRTL() {
    return window.getComputedStyle(root).direction === 'rtl';
  }

  function pageWidth() {
    return window.innerWidth;
  }

  function pageCount() {
    if (isFixed || isScroll()) {
      return 1;
    }
    return Math.max(1, Math.round(scroller().scrollWidth / pageWidth()));
  }

  function currentPage() {
    if (isFixed || isScroll()) {
      return 0;
    }
    return Math.round(Math.abs(scroller().scrollLeft) / pageWidth());
  }

  function scrollTo(left, top, animated) {
    var element = scroller();
    if (animated && 'scrollBehavior' in root.style) {
      element.scrollTo({ left: left, top: top, behavior: 'smooth' });
    } else {
      element.scrollLeft = left;
      element.scrollTop = top;
    }
    scheduleReport();
  }

  function scrollToPage(page, animated) {
    page = Math.max(0, Math.min(pageCount() - 1, page));
    scrollTo(page * pageWidth() * (isRTL() ? -1 : 1), 0, animated);
  }

  function progression() {
    if (isFixed) {
      return 0;
    }
    var element = scroller();
    if (isScroll()) {
      var max = element.scrollHeight - window.innerHeight;
      return max > 0 ? Math.max(0, Math.min(1, element.scrollTop / max)) : 0;
    }
    return currentPage() / pageCount();
  }

  function goToProgression(value, animated) {
    value = Math.max(0, Math.min(1, value || 0));
    if (isFixed) {
      scheduleReport();
      return true;
    }
    if (isScroll()) {
      var max = scroller().scrollHeight - window.innerHeight;
      scrollTo(0, Math.max(0, max) * value, animated);
    } else {
      scrollToPage(Math.floor(value * pageCount() + 1e-6), animated);
    }
    return true;
  }

  function goForward(animated) {
    if (isFixed) {
      return false;
    }
    var element = scroller();
    if (isScroll()) {
      if (element.scrollTop + window.innerHeight >= element.scrollHeight - 2) {
        return false;
      }
      scrollTo(0, element.scrollTop + window.innerHeight * 0.9, animated);
      return true;
    }
    var page = currentPage();
    if (page >= pageCount() - 1) {
      return false;
    }
    scrollToPage(page + 1, animated);
    return true;
  }

  function goBackward(animated) {
    if (isFixed) {
      return false;
    }
    var element = scroller();
    if (isScroll()) {
      if (element.scrollTop <= 1) {
        return false;
      }
      scrollTo(0, Math.max(0, element.scrollTop - window.innerHeight * 0.9), animated);
      return true;
    }
    var page = currentPage();
    if (page <= 0) {
      return false;
    }
    scrollToPage(page - 1, animated);
    return true;
  }

  function scrollToRect(rect, animated) {
    if (!rect || isFixed) {
      return;
    }
    var element = scroller();
    if (isScroll()) {
      scrollTo(0, Math.max(0, rect.top + element.scrollTop - window.innerHeight / 4), animated);
      return;
    }
    var x = rect.left + 1 + element.scrollLeft;
    var page = isRTL() ? Math.ceil(-x / pageWidth()) : Math.floor(x / pageWidth());
    scrollToPage(page, animated);
  }

  function firstRect(rangeOrElement) {
    var rects = rangeOrElement.getClientRects();
    for (var i = 0; i < rects.length; i++) {
      if (rects[i].width > 0 || rects[i].height > 0) {
        return rects[i];
      }
    }
    return rangeOrElement.getBoundingClientRect();
  }

  function scrollToId(id, animated) {
    var element = document.getElementById(id);
    if (!element) {
      return false;
    }
    scrollToRect(firstRect(element), animated);
    return true;
  }

  function goToLocator(locator, animated) {
    locator = locator || {};
    var locations = locator.locations || {};
    var text = locator.text || {};
    if (isFixed) {
      scheduleReport();
      return true;
    }
    var fragments = locations.fragments || [];
    for (var i = 0; i < fragments.length; i++) {
      if (fragments[i].indexOf('=') === -1 && scrollToId(fragments[i], animated)) {
        return true;
      }
    }
    if (locations.cssSelector) {
      try {
        var element = document.querySelector(locations.cssSelector);
        if (element) {
          scrollToRect(firstRect(element), animated);
          return true;
        }
      } catch (e) {
        /* Invalid selector. */
      }
    }
    if (text.highlight) {
      var range = rangeFromText(text);
      if (range) {
        scrollToRect(firstRect(range), animated);
        return true;
      }
    }
    return goToProgression(locations.progression || 0, animated);
  }

  function report() {
    if (!isReady) {
      return;
    }
    lastProgression = progression();
    post({ type: 'progression', progression: lastProgression, page: currentPage(), pageCount: pageCount() });
  }

  function scheduleReport() {
    clearTimeout(reportTimer);
    reportTimer = setTimeout(report, 80);
  }

  function relayout() {
    if (!isReady) {
      return;
    }
    if (isFixed) {
      layoutFixed();
      return;
    }
    goToProgression(lastProgression, false);
  }

  // ---------------------------------------------------------------------------
  // Text model: whitespace-collapsed text of the body, mapped to DOM positions.

  function isSpace(c) {
    return /\s/.test(c);
  }

  function normalize(string) {
    return (string || '').replace(/\s+/g, ' ');
  }

  function buildTextIndex() {
    var chars = [];
    var nodeIndexes = [];
    var offsets = [];
    var nodes = [];
    var body = document.body;
    if (!body) {
      return { text: '', nodes: nodes, nodeIndexes: nodeIndexes, offsets: offsets };
    }
    var walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        var parent = node.parentNode;
        var name = parent ? parent.nodeName.toLowerCase() : '';
        return name === 'script' || name === 'style' || name === 'noscript' ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
      }
    });
    var lastWasSpace = true;
    var node;
    while ((node = walker.nextNode())) {
      var data = node.data;
      var index = nodes.push(node) - 1;
      for (var i = 0; i < data.length; i++) {
        var c = data.charAt(i);
        if (isSpace(c)) {
          if (lastWasSpace) {
            continue;
          }
          chars.push(' ');
          lastWasSpace = true;
        } else {
          chars.push(c);
          lastWasSpace = false;
        }
        nodeIndexes.push(index);
        offsets.push(i);
      }
    }
    return { text: chars.join(''), nodes: nodes, nodeIndexes: nodeIndexes, offsets: offsets };
  }

  function rangeFromText(text) {
    var highlight = normalize(text.highlight).trim();
    if (!highlight) {
      return null;
    }
    var before = normalize(text.before || '');
    var after = normalize(text.after || '');
    var index = buildTextIndex();
    var candidates = [
      [before + highlight + after, before.length],
      [before.slice(-16) + highlight, Math.min(16, before.length)],
      [highlight + after.slice(0, 16), 0],
      [before.trim().slice(-16) + highlight, Math.min(16, before.trim().length)],
      [highlight, 0]
    ];
    var start = -1;
    for (var i = 0; i < candidates.length && start === -1; i++) {
      var candidate = candidates[i][0];
      if (!candidate) {
        continue;
      }
      var found = index.text.indexOf(candidate);
      if (found !== -1) {
        start = found + candidates[i][1];
      }
    }
    if (start === -1) {
      return null;
    }
    var end = start + highlight.length - 1;
    if (end >= index.offsets.length) {
      return null;
    }
    var range = document.createRange();
    range.setStart(index.nodes[index.nodeIndexes[start]], index.offsets[start]);
    range.setEnd(index.nodes[index.nodeIndexes[end]], index.offsets[end] + 1);
    return range;
  }

  // ---------------------------------------------------------------------------
  // Selection

  function getSelectionInfo() {
    var selection = window.getSelection();
    if (!selection || selection.isCollapsed || selection.rangeCount === 0 || !document.body) {
      return null;
    }
    var range = selection.getRangeAt(0);
    var highlight = normalize(selection.toString()).trim();
    if (!highlight) {
      return null;
    }
    var beforeRange = document.createRange();
    beforeRange.setStart(document.body, 0);
    beforeRange.setEnd(range.startContainer, range.startOffset);
    var afterRange = document.createRange();
    afterRange.setStart(range.endContainer, range.endOffset);
    afterRange.setEnd(document.body, document.body.childNodes.length);
    var rect = range.getBoundingClientRect();
    return {
      text: {
        before: normalize(beforeRange.toString()).slice(-32),
        highlight: highlight,
        after: normalize(afterRange.toString()).slice(0, 32)
      },
      rect: { x: rect.left, y: rect.top, width: rect.width, height: rect.height },
      progression: progression()
    };
  }

  // 返回选区首个正文字符所在的完整段落，不修改选区或正文 DOM。
  // Range 使用正文顺序，所以反向拖选和跨列选择都取相同的起始段落。
  function getSelectionParagraph(text) {
    if (!document.body) {
      return null;
    }
    var selection = window.getSelection();
    var range = selection && !selection.isCollapsed && selection.rangeCount > 0 ? selection.getRangeAt(0) : null;
    if (text) {
      // 菜单显示后选区可能被清除；只在当前选区与传入快照一致时使用它。
      var live = range ? getSelectionInfo() : null;
      var matches = live && ['before', 'highlight', 'after'].every(function (key) {
        return normalize(live.text[key]).trim() === normalize(text[key]).trim();
      });
      range = matches ? range : rangeFromText(text);
    }
    if (!range) {
      return null;
    }
    var index = buildTextIndex();
    var block = null;
    for (var i = 0; i < index.text.length; i++) {
      if (isSpace(index.text.charAt(i))) {
        continue;
      }
      var node = index.nodes[index.nodeIndexes[i]];
      var offset = index.offsets[i];
      // 同时比较字符两端，排除恰好位于选区边界之外的相邻段落。
      if (range.comparePoint(node, offset) === 0 && range.comparePoint(node, offset + 1) === 0) {
        block = blockOf(node);
        break;
      }
    }
    if (!block) {
      return null;
    }
    var start = -1, end = -1;
    for (var j = 0; j < index.text.length; j++) {
      if (block.contains(index.nodes[index.nodeIndexes[j]]) && !isSpace(index.text.charAt(j))) {
        start = start < 0 ? j : start;
        end = j;
      }
    }
    if (start < 0) {
      return null;
    }
    // 从同一份全局文本索引取正文及上下文，避免跨文本节点的空白折叠产生定位偏差。
    return {
      text: {
        before: index.text.slice(Math.max(0, start - 32), start),
        highlight: index.text.slice(start, end + 1),
        after: index.text.slice(end + 1, end + 33)
      }
    };
  }

  function clearSelection() {
    var selection = window.getSelection();
    if (selection) {
      selection.removeAllRanges();
    }
  }

  // ---------------------------------------------------------------------------
  // Decorations: the decorated text is wrapped in <span class="rd-decoration">.

  function unwrap(span) {
    var parent = span.parentNode;
    if (!parent) {
      return;
    }
    while (span.firstChild) {
      parent.insertBefore(span.firstChild, span);
    }
    parent.removeChild(span);
    parent.normalize();
  }

  function decorationSpans(group, id) {
    var spans = document.querySelectorAll('.rd-decoration');
    var result = [];
    for (var i = 0; i < spans.length; i++) {
      if (spans[i].getAttribute('data-rd-group') === group && (id == null || spans[i].getAttribute('data-rd-id') === id)) {
        result.push(spans[i]);
      }
    }
    return result;
  }

  function wrapRange(range, decoration, group) {
    var container = range.commonAncestorContainer;
    if (container.nodeType === Node.TEXT_NODE) {
      container = container.parentNode;
    }
    var segments = [];
    var walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT, null);
    var node;
    while ((node = walker.nextNode())) {
      if (!range.intersectsNode(node)) {
        continue;
      }
      var start = node === range.startContainer ? range.startOffset : 0;
      var end = node === range.endContainer ? range.endOffset : node.data.length;
      if (start < end && node.data.slice(start, end).trim()) {
        segments.push([node, start, end]);
      }
    }
    segments.forEach(function (segment) {
      var target = segment[0];
      if (segment[1] > 0) {
        target = target.splitText(segment[1]);
      }
      if (segment[2] - segment[1] < target.data.length) {
        target.splitText(segment[2] - segment[1]);
      }
      var span = document.createElement('span');
      span.setAttribute('class', 'rd-decoration rd-decoration-' + (decoration.style || 'highlight'));
      span.setAttribute('data-rd-group', group);
      span.setAttribute('data-rd-id', decoration.id);
      span.style.setProperty('--rd-decoration-color', decoration.color || 'rgba(255, 213, 0, 0.35)');
      target.parentNode.insertBefore(span, target);
      span.appendChild(target);
    });
  }

  function setDecorations(group, decorations, options) {
    decorationSpans(group).forEach(unwrap);
    var badges = [];
    (decorations || []).forEach(function (decoration) {
      var text = (decoration.locator || {}).text;
      var range = text ? rangeFromText(text) : null;
      if (range) {
        badges.push({ id: decoration.id, color: decoration.color, block: blockOf(range.startContainer) });
        wrapRange(range, decoration, group);
      }
    });
    setBadges(group, options && options.badges ? badges : []);
    return true;
  }

  // ---------------------------------------------------------------------------
  // Paragraph badges: a bubble at the end of each paragraph holding decorations of
  // a group, with their count. The bubble is an empty element drawn by CSS, so it
  // adds no text to the document and the text model (locators, selection) is unchanged.

  function blockOf(node) {
    var element = node.nodeType === Node.ELEMENT_NODE ? node : node.parentNode;
    while (element && element !== document.body && element.nodeType === Node.ELEMENT_NODE) {
      var display = window.getComputedStyle(element).display || '';
      if (display.indexOf('inline') !== 0 && display !== 'contents' && display !== 'none') {
        return element;
      }
      element = element.parentNode;
    }
    return document.body;
  }

  function badgeElements(group) {
    var badges = document.querySelectorAll('.rd-badge');
    var result = [];
    for (var i = 0; i < badges.length; i++) {
      if (badges[i].getAttribute('data-rd-group') === group) {
        result.push(badges[i]);
      }
    }
    return result;
  }

  function setBadges(group, entries) {
    badgeElements(group).forEach(function (badge) {
      badge.parentNode.removeChild(badge);
    });
    var blocks = [];
    var groups = [];
    entries.forEach(function (entry) {
      var index = blocks.indexOf(entry.block);
      if (index === -1) {
        blocks.push(entry.block);
        groups.push([entry]);
      } else {
        groups[index].push(entry);
      }
    });
    blocks.forEach(function (block, index) {
      var badge = document.createElement('span');
      badge.setAttribute('class', 'rd-badge');
      badge.setAttribute('data-rd-group', group);
      badge.setAttribute('data-rd-ids', JSON.stringify(groups[index].map(function (entry) { return entry.id; })));
      badge.setAttribute('data-rd-count', String(groups[index].length > 99 ? '99+' : groups[index].length));
      badge.style.setProperty('--rd-decoration-color', groups[index][0].color || 'rgba(255, 149, 0, 1)');
      block.appendChild(badge);
    });
  }

  function boundingRectOf(elements) {
    var left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
    elements.forEach(function (element) {
      var rect = element.getBoundingClientRect();
      left = Math.min(left, rect.left);
      top = Math.min(top, rect.top);
      right = Math.max(right, rect.right);
      bottom = Math.max(bottom, rect.bottom);
    });
    return left === Infinity ? null : { x: left, y: top, width: right - left, height: bottom - top };
  }

  // ---------------------------------------------------------------------------
  // Footnotes

  function epubTypes(element) {
    var value = element.getAttributeNS(OPS_NS, 'type') || element.getAttribute('epub:type') || '';
    return value.split(/\s+/);
  }

  function footnoteText(element) {
    if (!element) {
      return null;
    }
    var target = element;
    if (!normalize(target.textContent).trim() && target.parentElement) {
      target = target.parentElement;
    }
    var clone = target.cloneNode(true);
    var links = clone.querySelectorAll('a');
    for (var i = 0; i < links.length; i++) {
      var types = epubTypes(links[i]);
      if (types.indexOf('backlink') !== -1 || links[i].getAttribute('role') === 'doc-backlink') {
        links[i].parentNode.removeChild(links[i]);
      }
    }
    return normalize(clone.textContent).trim() || null;
  }

  function resolveFootnote(url) {
    var parts = url.split('#');
    var id = parts.length > 1 ? decodeURIComponent(parts[1]) : null;
    if (!id) {
      return Promise.resolve(null);
    }
    if (parts[0] === window.location.href.split('#')[0]) {
      return Promise.resolve(footnoteText(document.getElementById(id)));
    }
    return fetch(parts[0]).then(function (response) {
      return response.text();
    }).then(function (source) {
      var parser = new DOMParser();
      var doc = parser.parseFromString(source, 'application/xhtml+xml');
      if (doc.getElementsByTagName('parsererror').length > 0) {
        doc = parser.parseFromString(source, 'text/html');
      }
      return footnoteText(doc.getElementById(id));
    }).catch(function () {
      return null;
    });
  }

  // ---------------------------------------------------------------------------
  // Events

  function closest(element, selector) {
    while (element && element.nodeType === Node.ELEMENT_NODE) {
      if (element.matches && element.matches(selector)) {
        return element;
      }
      element = element.parentNode;
    }
    return null;
  }

  function isInteractive(element) {
    return !!closest(element, 'a, button, input, select, textarea, label, video, audio, details, summary, [onclick], [contenteditable]');
  }

  document.addEventListener('click', function (event) {
    var link = closest(event.target, 'a[href]');
    if (!link || epubTypes(link).indexOf('noteref') === -1) {
      return;
    }
    event.preventDefault();
    event.stopPropagation();
    var href = link.href;
    resolveFootnote(href).then(function (text) {
      post(text ? { type: 'footnote', text: text, href: href } : { type: 'link', href: href });
    });
  }, true);

  document.addEventListener('click', function (event) {
    if (event.defaultPrevented) {
      return;
    }
    var badge = closest(event.target, '.rd-badge');
    if (badge) {
      var ids = [];
      try {
        ids = JSON.parse(badge.getAttribute('data-rd-ids') || '[]');
      } catch (e) {
        /* Invalid attribute. */
      }
      post({ type: 'decorationBadgeActivated', group: badge.getAttribute('data-rd-group'), ids: ids, rect: boundingRectOf([badge]) });
      event.preventDefault();
      return;
    }
    var decoration = closest(event.target, '.rd-decoration');
    if (decoration) {
      var group = decoration.getAttribute('data-rd-group');
      var id = decoration.getAttribute('data-rd-id');
      post({ type: 'decorationActivated', group: group, id: id, rect: boundingRectOf(decorationSpans(group, id)) });
      event.preventDefault();
      return;
    }
    var selection = window.getSelection();
    if ((selection && !selection.isCollapsed) || isInteractive(event.target)) {
      return;
    }
    post({ type: 'tap', x: event.clientX, y: event.clientY });
  }, false);

  window.addEventListener('scroll', scheduleReport, { passive: true });

  var resizeTimer = null;
  window.addEventListener('resize', function () {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(relayout, 50);
  });

  // ---------------------------------------------------------------------------
  // Public API

  window.readium = {
    __initialized: true,
    setPreferences: function (newPrefs) {
      var current = lastProgression;
      applyPreferences(newPrefs);
      if (!isFixed) {
        window.requestAnimationFrame(function () {
          goToProgression(current, false);
        });
      }
      return true;
    },
    goForward: goForward,
    goBackward: goBackward,
    goToProgression: goToProgression,
    goToLocator: goToLocator,
    scrollToId: scrollToId,
    setDecorations: setDecorations,
    getSelection: getSelectionInfo,
    getSelectionParagraph: getSelectionParagraph,
    clearSelection: clearSelection,
    progression: progression,
    pageCount: pageCount,
    report: report
  };

  function start() {
    applyPreferences(prefs);
    window.requestAnimationFrame(function () {
      window.requestAnimationFrame(function () {
        isReady = true;
        post({ type: 'ready', pageCount: pageCount(), fixed: isFixed });
      });
    });
  }

  setupViewport();
  setupStyles();
  applyPreferences(prefs);
  if (document.readyState === 'complete') {
    start();
  } else {
    window.addEventListener('load', start);
  }
})();

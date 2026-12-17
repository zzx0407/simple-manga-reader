import Foundation

enum NovelReaderScript {
    static let source = #"""
    (function() {
      if (window.NovelReader) { return; }
      const NR = {
        config: null,
        mode: 'scroll',
        original: false,
        chromeVisible: false,
        edgeLockedUntil: 0,
        page: 0,
        totalPages: 1,
        contentEl: null,
        lastSelectionSent: '',
        selectionTimer: null,
        stateTimer: null,
        relayoutTimer: null,
        suppressClick: false,
        listenersAttached: false,
        pageAnimation: null,
        touchStart: null,

        post: function(type, payload) {
          try {
            const message = Object.assign({ type: type }, payload || {});
            window.webkit.messageHandlers.novel.postMessage(message);
          } catch (e) {}
        },

        resolveContent: function() {
          return document.getElementById('nr-content') || document.body;
        },

        isCustom: function() {
          return !!document.getElementById('nr-content');
        },

        applyVars: function() {
          const c = this.config;
          if (!c) return;
          const root = document.documentElement;
          root.style.setProperty('--nr-font-size', c.fontSize + 'px');
          root.style.setProperty('--nr-line-height', String(c.lineHeight));
          root.style.setProperty('--nr-para-gap', c.paragraphSpacing + 'px');
          root.style.setProperty('--nr-page-margin', c.pageMargin + 'px');
          root.style.setProperty('--nr-v-margin', Math.max(18, Math.round(c.pageMargin * 0.9)) + 'px');
          root.style.setProperty('--nr-indent', c.indent ? '2em' : '0');
          root.style.setProperty('--nr-align', c.alignment);
          root.style.setProperty('--nr-bg', c.background);
          root.style.setProperty('--nr-fg', c.foreground);
          root.style.setProperty('--nr-font', c.fontFamily);
          if (c.isDark) root.classList.add('nr-dark');
          else root.classList.remove('nr-dark');
        },

        applyCustomModeClass: function() {
          const root = document.documentElement;
          root.classList.toggle('nr-paged', this.mode === 'paged');
          root.classList.toggle('nr-scroll', this.mode === 'scroll');
        },

        wrapOriginalPaged: function() {
          let wrap = document.getElementById('__nr_original_paged');
          if (wrap) {
            this.contentEl = wrap;
            return wrap;
          }
          const body = document.body;
          wrap = document.createElement('div');
          wrap.id = '__nr_original_paged';
          while (body.firstChild) wrap.appendChild(body.firstChild);
          body.appendChild(wrap);
          this.contentEl = wrap;
          return wrap;
        },

        unwrapOriginalPaged: function() {
          const wrap = document.getElementById('__nr_original_paged');
          if (!wrap) return;
          const body = document.body;
          while (wrap.firstChild) body.insertBefore(wrap.firstChild, wrap);
          body.removeChild(wrap);
          this.contentEl = body;
        },

        setupPagedStyleOriginal: function() {
          const html = document.documentElement;
          let style = document.getElementById('__nr_original_paged_style');
          if (this.mode !== 'paged') {
            html.classList.remove('nr-paged');
            if (style) style.remove();
            this.unwrapOriginalPaged();
            if (this.contentEl) {
              this.contentEl.style.transition = '';
              this.contentEl.style.transform = '';
            }
            return;
          }
          const wrap = this.wrapOriginalPaged();
          if (!style) {
            style = document.createElement('style');
            style.id = '__nr_original_paged_style';
            document.head.appendChild(style);
          }
          const m = Math.max(8, Number(this.config.pageMargin) || 20);
          const vm = Math.max(18, Math.round(m * 0.9));
          style.textContent = `
            html.nr-paged, html.nr-paged body { overflow: hidden !important; }
            html.nr-paged { height: 100% !important; width: 100% !important; }
            html.nr-paged body {
              display: block !important;
              box-sizing: border-box !important;
              width: 100% !important;
              max-width: none !important;
              height: 100% !important;
              max-height: none !important;
              min-height: 0 !important;
              margin: 0 !important;
              padding: 0 !important;
              overflow: hidden !important;
            }
            html.nr-paged #__nr_original_paged {
              display: block !important;
              box-sizing: content-box !important;
              width: calc(100vw - ${m * 2}px) !important;
              max-width: none !important;
              height: calc(100vh - ${vm * 2}px) !important;
              max-height: none !important;
              min-height: 0 !important;
              margin: ${vm}px ${m}px !important;
              padding: 0 !important;
              column-width: calc(100vw - ${m * 2}px) !important;
              column-gap: ${m * 2}px !important;
              column-fill: auto !important;
              overflow: visible !important;
              transform: translate3d(0px, 0px, 0px);
              -webkit-backface-visibility: hidden;
              backface-visibility: hidden;
              will-change: transform;
            }
            html.nr-paged #__nr_original_paged img, html.nr-paged #__nr_original_paged svg, html.nr-paged #__nr_original_paged image {
              max-width: 100% !important;
              max-height: calc(100vh - ${vm * 2}px) !important;
              height: auto !important;
              break-inside: avoid !important;
            }
            html.nr-paged #__nr_original_paged p, html.nr-paged #__nr_original_paged h1, html.nr-paged #__nr_original_paged h2,
            html.nr-paged #__nr_original_paged h3, html.nr-paged #__nr_original_paged h4, html.nr-paged #__nr_original_paged li,
            html.nr-paged #__nr_original_paged blockquote, html.nr-paged #__nr_original_paged figure,
            html.nr-paged #__nr_original_paged table, html.nr-paged #__nr_original_paged pre { break-inside: avoid-column !important; }
          `;
          html.classList.add('nr-paged');
          this.contentEl = wrap;
          this.cancelPageAnimation();
          wrap.style.transform = 'translate3d(0px, 0px, 0px)';
          this.page = 0;
          this.totalPages = 1;
          this.recalcPaged();
        },

        cancelPageAnimation: function() {
          if (this.pageAnimation) {
            try { this.pageAnimation.cancel(); } catch (e) {}
            this.pageAnimation = null;
          }
        },

        applyMode: function() {
          this.contentEl = this.resolveContent();
          this.edgeLockedUntil = Date.now() + 450;
          this.cancelPageAnimation();
          if (this.isCustom()) {
            this.applyCustomModeClass();
            if (this.contentEl) {
              this.contentEl.style.transition = '';
              this.contentEl.style.transform = '';
            }
            this.page = 0;
            this.totalPages = 1;
            if (this.mode === 'paged') this.recalcPaged();
          } else {
            this.setupPagedStyleOriginal();
          }
        },

        setChromeVisible: function(visible) {
          this.chromeVisible = !!visible;
        },

        setup: function(config) {
          this.config = config;
          this.original = !!config.original;
          this.mode = config.mode === 'paged' ? 'paged' : 'scroll';
          if (!this.original) this.applyVars();
          this.contentEl = this.resolveContent();
          this.attachListeners();
          this.applyMode();
          this.watchLayout();
        },

        applyConfig: function(config) {
          const fraction = this.getFraction();
          this.config = config;
          this.original = !!config.original;
          this.mode = config.mode === 'paged' ? 'paged' : 'scroll';
          if (!this.original) this.applyVars();
          this.contentEl = this.resolveContent();
          this.applyMode();
          this.restoreFraction(fraction, true);
          this.postState();
        },

        attachListeners: function() {
          if (this.listenersAttached) return;
          this.listenersAttached = true;
          const self = this;

          document.addEventListener('click', function(e) {
            if (self.suppressClick) {
              self.suppressClick = false;
              return;
            }
            const target = e.target;
            if (!self.chromeVisible && target && target.closest) {
              const img = target.closest('img');
              if (img) {
                e.preventDefault();
                const src = img.currentSrc || img.src || '';
                if (src) self.post('image', { src: src });
                return;
              }
              const svg = target.closest('svg');
              if (svg) {
                const imageEl = svg.querySelector('image');
                let href = '';
                if (imageEl) {
                  href = imageEl.getAttribute('href') || imageEl.getAttributeNS('http://www.w3.org/1999/xlink', 'href') || '';
                }
                if (!href) {
                  const useEl = svg.querySelector('use');
                  if (useEl) {
                    href = useEl.getAttribute('href') || useEl.getAttributeNS('http://www.w3.org/1999/xlink', 'href') || '';
                  }
                }
                if (href) {
                  try { href = new URL(href, document.baseURI).href; } catch (err) {}
                  if (href.indexOf('data:') === 0 || href.indexOf('file:') === 0) {
                    e.preventDefault();
                    self.post('image', { src: href });
                    return;
                  }
                }
              }
            }
            if (target && target.closest) {
              const link = target.closest('a');
              if (link) {
                e.preventDefault();
                const href = link.getAttribute('href') || '';
                if (href.charAt(0) === '#') {
                  const id = href.slice(1);
                  let el = null;
                  try { el = document.getElementById(id) || document.getElementsByName(id)[0]; } catch (err) {}
                  if (el) self.scrollElementIntoView(el);
                }
                return;
              }
            }
            const sel = window.getSelection();
            if (sel && sel.toString().trim().length > 0) return;
            if (self.mode === 'paged') {
              if (self.chromeVisible) {
                self.post('toggleChrome', {});
                return;
              }
              const ratio = e.clientX / Math.max(1, window.innerWidth);
              if (ratio < 0.28) self.turnPage(-1, true);
              else if (ratio > 0.72) self.turnPage(1, true);
              else self.post('toggleChrome', {});
            } else {
              self.post('toggleChrome', {});
            }
          });

          document.addEventListener('touchstart', function(e) {
            if (e.touches.length !== 1) {
              self.touchStart = null;
              return;
            }
            const sel = window.getSelection();
            if (sel && sel.toString().trim().length > 0) {
              self.touchStart = null;
              return;
            }
            let atTop = false;
            let atBottom = false;
            if (self.mode === 'scroll') {
              const sc = document.scrollingElement || document.documentElement;
              const max = Math.max(0, sc.scrollHeight - window.innerHeight);
              const top = window.scrollY || sc.scrollTop || 0;
              atTop = top <= 1;
              atBottom = top >= max - 1;
            }
            self.touchStart = {
              x: e.touches[0].clientX,
              y: e.touches[0].clientY,
              t: Date.now(),
              atTop: atTop,
              atBottom: atBottom
            };
          }, { passive: true });

          document.addEventListener('touchend', function(e) {
            const start = self.touchStart;
            self.touchStart = null;
            if (!start) return;
            if (!e.changedTouches || !e.changedTouches.length) return;
            const touch = e.changedTouches[0];
            const dx = touch.clientX - start.x;
            const dy = touch.clientY - start.y;
            const dt = Date.now() - start.t;
            if (self.mode === 'paged') {
              if (Math.abs(dx) > 45 && Math.abs(dx) > Math.abs(dy) * 1.3 && dt < 700) {
                self.suppressClick = true;
                setTimeout(function() { self.suppressClick = false; }, 350);
                if (dx < 0) self.turnPage(1, true);
                else self.turnPage(-1, true);
              }
              return;
            }
            if (self.mode === 'scroll' && dt < 900 && Math.abs(dy) > Math.abs(dx) * 1.3) {
              const threshold = Math.min(72, Math.max(44, window.innerHeight * 0.08));
              if (start.atBottom && dy < -threshold) {
                self.triggerEdge('next');
              } else if (start.atTop && dy > threshold) {
                self.triggerEdge('prev');
              }
            }
          }, { passive: true });

          document.addEventListener('selectionchange', function() {
            clearTimeout(self.selectionTimer);
            self.selectionTimer = setTimeout(function() { self.reportSelection(); }, 200);
          });

          window.addEventListener('scroll', function() {
            if (self.mode === 'scroll') {
              self.handleScrollEdge();
              self.scheduleState();
            }
          }, { passive: true });

          window.addEventListener('resize', function() { self.scheduleRelayout(); });
          window.addEventListener('orientationchange', function() {
            setTimeout(function() { self.scheduleRelayout(); }, 180);
          });
        },

        watchLayout: function() {
          const self = this;
          if (document.fonts && document.fonts.ready) {
            document.fonts.ready.then(function() { self.scheduleRelayout(); }).catch(function() {});
          }
          const images = document.querySelectorAll('img');
          images.forEach(function(img) {
            if (!img.complete) {
              img.addEventListener('load', function() { self.scheduleRelayout(); });
              img.addEventListener('error', function() { self.scheduleRelayout(); });
            }
          });
          if (document.readyState !== 'complete') {
            window.addEventListener('load', function() { self.scheduleRelayout(); });
          }
          setTimeout(function() { self.scheduleRelayout(); }, 400);
        },

        scheduleRelayout: function() {
          const self = this;
          clearTimeout(this.relayoutTimer);
          this.relayoutTimer = setTimeout(function() { self.relayoutPreservingFraction(); }, 120);
        },

        relayoutPreservingFraction: function() {
          const fraction = this.getFraction();
          if (this.mode === 'paged') {
            this.contentEl = this.contentEl || this.resolveContent();
            this.recalcPaged();
            const maxPage = Math.max(0, this.totalPages - 1);
            this.page = Math.min(Math.max(Math.round(fraction * maxPage), 0), maxPage);
            this.applyPageTransform();
          }
          this.postState();
        },

        recalcPaged: function() {
          const el = this.contentEl || this.resolveContent();
          if (!el) return;
          const gap = Math.max(16, (Number(this.config.pageMargin) || 20) * 2);
          const vw = Math.max(1, window.innerWidth);
          const sw = el.scrollWidth;
          let total = Math.round((sw + gap) / vw);
          if (!Number.isFinite(total) || total < 1) total = 1;
          this.totalPages = total;
          this.page = Math.min(Math.max(this.page, 0), total - 1);
          this.applyPageTransform();
        },

        applyPageTransform: function(animated) {
          const el = this.contentEl || this.resolveContent();
          if (!el) return;
          if (this.mode !== 'paged' || !Number.isFinite(this.page)) return;
          const vw = Math.max(1, window.innerWidth);
          const x = -this.page * vw;
          const value = 'translate3d(' + x + 'px, 0px, 0px)';
          if (animated === true) {
            let from = 'translate3d(0px, 0px, 0px)';
            try {
              const computed = window.getComputedStyle(el).transform;
              if (computed && computed !== 'none') {
                const match = computed.match(/^matrix(3d)?\\((.+)\\)$/);
                if (match) {
                  const parts = match[2].split(',').map(Number);
                  if (match[1] && parts.length >= 14) {
                    from = 'translate3d(' + (parts[12] || 0) + 'px, ' + (parts[13] || 0) + 'px, 0px)';
                  } else if (parts.length >= 6) {
                    from = 'translate3d(' + (parts[4] || 0) + 'px, ' + (parts[5] || 0) + 'px, 0px)';
                  }
                }
              }
            } catch (e) {}
            this.cancelPageAnimation();
            el.style.transition = 'none';
            if (el.animate) {
              const animation = el.animate(
                [{ transform: from }, { transform: value }],
                { duration: 240, easing: 'cubic-bezier(0.22, 0.75, 0.25, 1)' }
              );
              const self = this;
              this.pageAnimation = animation;
              animation.onfinish = function() {
                if (self.pageAnimation === animation) self.pageAnimation = null;
              };
              animation.oncancel = function() {
                if (self.pageAnimation === animation) self.pageAnimation = null;
              };
              el.style.transform = value;
            } else {
              el.style.transform = value;
            }
          } else {
            this.cancelPageAnimation();
            el.style.transition = 'none';
            el.style.transform = value;
            void el.offsetWidth;
            el.style.transition = '';
          }
        },

        handleScrollEdge: function() {
          if (this.mode !== 'scroll') return;
          const now = Date.now();
          if (now < this.edgeLockedUntil) return;
          const sc = document.scrollingElement || document.documentElement;
          const max = sc.scrollHeight - window.innerHeight;
          if (max <= 1) return;
          const top = window.scrollY || sc.scrollTop || 0;
          const threshold = Math.min(72, Math.max(44, window.innerHeight * 0.08));
          if (top >= max + threshold) {
            this.triggerEdge('next');
          } else if (top <= -threshold) {
            this.triggerEdge('prev');
          }
        },

        triggerEdge: function(direction) {
          const now = Date.now();
          if (now < this.edgeLockedUntil) return;
          this.edgeLockedUntil = now + 900;
          this.post('edge', { direction: direction });
        },

        getFraction: function() {
          if (this.mode === 'paged') {
            return this.totalPages > 1 ? this.page / (this.totalPages - 1) : 0;
          }
          const sc = document.scrollingElement || document.documentElement;
          const max = sc.scrollHeight - window.innerHeight;
          if (max <= 1) return 0;
          const top = window.scrollY || sc.scrollTop || 0;
          return Math.min(1, Math.max(0, top / max));
        },

        restoreFraction: function(fraction, silent) {
          let f = Number(fraction);
          if (!Number.isFinite(f)) f = 0;
          f = Math.min(1, Math.max(0, f));
          this.edgeLockedUntil = Date.now() + 650;
          if (this.mode === 'paged') {
            this.contentEl = this.contentEl || this.resolveContent();
            this.recalcPaged();
            const maxPage = Math.max(0, this.totalPages - 1);
            this.page = Math.min(maxPage, Math.max(0, Math.round(f * maxPage)));
            this.applyPageTransform();
          } else {
            const sc = document.scrollingElement || document.documentElement;
            const max = Math.max(0, sc.scrollHeight - window.innerHeight);
            window.scrollTo(0, Math.round(max * f));
          }
          if (!silent) this.postState();
        },

        scheduleState: function() {
          const self = this;
          if (this.stateTimer) return;
          this.stateTimer = setTimeout(function() {
            self.stateTimer = null;
            self.postState();
          }, 80);
        },

        getSnippet: function() {
          const el = this.contentEl || this.resolveContent();
          if (!el) return '';
          const text = (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
          if (!text) return '';
          const f = this.getFraction();
          const idx = Math.min(text.length - 1, Math.max(0, Math.round(f * Math.max(0, text.length - 1))));
          const start = Math.max(0, idx - 24);
          const end = Math.min(text.length, idx + 42);
          return (start > 0 ? '…' : '') + text.slice(start, end).trim() + (end < text.length ? '…' : '');
        },

        postState: function() {
          this.post('state', {
            page: this.page,
            totalPages: this.totalPages,
            fraction: this.getFraction(),
            snippet: this.getSnippet()
          });
        },

        turnPage: function(delta, animated) {
          if (this.mode !== 'paged') return;
          const target = this.page + delta;
          if (target < 0) {
            this.post('edge', { direction: 'prev' });
            return;
          }
          if (target >= this.totalPages) {
            this.post('edge', { direction: 'next' });
            return;
          }
          this.page = target;
          this.applyPageTransform(animated === true);
          this.postState();
        },

        reportSelection: function() {
          const sel = window.getSelection();
          let raw = '';
          if (sel && sel.rangeCount > 0) raw = sel.toString();
          if (!raw || !raw.trim()) {
            if (this.lastSelectionSent) {
              this.lastSelectionSent = '';
              this.post('selection', { quote: '', occurrence: 0, startOffset: 0 });
            }
            return;
          }
          const range = sel.getRangeAt(0);
          const el = this.contentEl || this.resolveContent();
          if (!el || !el.contains(range.commonAncestorContainer)) return;
          let quote = raw;
          if (quote.length > 600) quote = quote.slice(0, 600);
          const pre = document.createRange();
          pre.selectNodeContents(el);
          try {
            pre.setEnd(range.startContainer, range.startOffset);
          } catch (e) {
            return;
          }
          const before = pre.toString();
          let occurrence = 0;
          let from = 0;
          while (true) {
            const idx = before.indexOf(quote, from);
            if (idx === -1) break;
            occurrence += 1;
            from = idx + Math.max(1, quote.length);
          }
          this.lastSelectionSent = quote;
          this.post('selection', {
            quote: quote,
            occurrence: occurrence,
            startOffset: before.length
          });
        },

        clearSelection: function() {
          try {
            const sel = window.getSelection();
            if (sel) sel.removeAllRanges();
          } catch (e) {}
          this.lastSelectionSent = '';
        },

        getTextNodes: function() {
          const el = this.contentEl || this.resolveContent();
          const nodes = [];
          if (!el) return nodes;
          const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, {
            acceptNode: function(node) {
              if (!node.nodeValue || !node.nodeValue.length) return NodeFilter.FILTER_REJECT;
              const parent = node.parentElement;
              if (parent && parent.closest('script,style,noscript')) return NodeFilter.FILTER_REJECT;
              return NodeFilter.FILTER_ACCEPT;
            }
          });
          let n;
          while ((n = walker.nextNode())) nodes.push(n);
          return nodes;
        },

        buildTextMap: function() {
          const nodes = this.getTextNodes();
          let total = 0;
          const entries = [];
          for (let i = 0; i < nodes.length; i++) {
            const len = nodes[i].nodeValue.length;
            entries.push({ node: nodes[i], start: total, end: total + len });
            total += len;
          }
          const text = nodes.map(function(n) { return n.nodeValue; }).join('');
          return { nodes: nodes, entries: entries, text: text };
        },

        locateRange: function(quote, occurrence, startOffset) {
          if (!quote) return null;
          const map = this.buildTextMap();
          const text = map.text;
          let start = -1;
          const preferred = Number(startOffset);
          if (Number.isFinite(preferred) && preferred >= 0 && text.substr(preferred, quote.length) === quote) {
            start = preferred;
          }
          if (start === -1) {
            let from = 0;
            const targetOcc = Math.max(0, Number(occurrence) || 0);
            for (let i = 0; i <= targetOcc; i++) {
              const idx = text.indexOf(quote, from);
              if (idx === -1) {
                start = -1;
                break;
              }
              start = idx;
              from = idx + Math.max(1, quote.length);
            }
          }
          if (start === -1) {
            const idx = text.indexOf(quote);
            if (idx === -1) return null;
            start = idx;
          }
          const end = Math.min(text.length, start + quote.length);
          if (end <= start) return null;
          let startEntry = null;
          let endEntry = null;
          for (let i = 0; i < map.entries.length; i++) {
            const entry = map.entries[i];
            if (!startEntry && start >= entry.start && start < entry.end) startEntry = entry;
            if (end > entry.start && end <= entry.end) {
              endEntry = entry;
              break;
            }
          }
          if (!startEntry || !endEntry) return null;
          const range = document.createRange();
          try {
            range.setStart(startEntry.node, start - startEntry.start);
            range.setEnd(endEntry.node, end - endEntry.start);
          } catch (e) {
            return null;
          }
          return range;
        },

        clearHighlights: function() {
          const marks = document.querySelectorAll('mark.novel-highlight');
          marks.forEach(function(mark) {
            const parent = mark.parentNode;
            if (!parent) return;
            while (mark.firstChild) parent.insertBefore(mark.firstChild, mark);
            parent.removeChild(mark);
          });
          const el = this.contentEl || this.resolveContent();
          if (el) el.normalize();
        },

        wrapRange: function(quote, occurrence, startOffset, className, id, temporary) {
          const range = this.locateRange(quote, occurrence, startOffset);
          if (!range) return null;
          try {
            const fragment = range.extractContents();
            const mark = document.createElement('mark');
            mark.className = className;
            if (id) mark.setAttribute('data-note-id', String(id));
            if (temporary) mark.id = '__nr_jump';
            mark.appendChild(fragment);
            range.insertNode(mark);
            return mark;
          } catch (e) {
            return null;
          }
        },

        applyHighlights: function(items) {
          this.clearHighlights();
          if (!Array.isArray(items)) return;
          const self = this;
          items.forEach(function(item) {
            if (!item || !item.quote) return;
            self.wrapRange(
              item.quote,
              Number(item.occurrence) || 0,
              Number(item.startOffset) || 0,
              'novel-highlight',
              item.id,
              false
            );
          });
        },

        scrollToQuote: function(quote, occurrence, startOffset) {
          const mark = this.wrapRange(quote, occurrence, startOffset, 'nr-flash', '', true);
          if (!mark) return false;
          this.scrollElementIntoView(mark);
          setTimeout(function() {
            const el = document.getElementById('__nr_jump');
            if (el && el.parentNode) {
              const parent = el.parentNode;
              while (el.firstChild) parent.insertBefore(el.firstChild, el);
              parent.removeChild(el);
              if (parent.normalize) parent.normalize();
            }
          }, 1700);
          return true;
        },

        scrollToAnchor: function(anchor) {
          if (!anchor) return false;
          let target = null;
          try { target = document.getElementById(anchor) || document.getElementsByName(anchor)[0]; } catch (e) {}
          if (!target) {
            try { target = document.querySelector('[id="' + CSS.escape(anchor) + '"]'); } catch (e) {}
          }
          if (!target) return false;
          this.scrollElementIntoView(target);
          return true;
        },

        scrollElementIntoView: function(target) {
          if (!target) return;
          if (this.mode === 'paged') {
            this.contentEl = this.contentEl || this.resolveContent();
            this.recalcPaged();
            const vw = Math.max(1, window.innerWidth);
            const current = this.page || 0;
            const rect = target.getBoundingClientRect();
            const absLeft = rect.left + current * vw;
            let page = Math.floor((absLeft + 6) / vw);
            if (!Number.isFinite(page)) page = 0;
            this.page = Math.min(Math.max(page, 0), this.totalPages - 1);
            this.applyPageTransform();
          } else {
            try {
              target.scrollIntoView({ block: 'center', inline: 'nearest' });
            } catch (e) {
              target.scrollIntoView();
            }
          }
          this.postState();
          const self = this;
          setTimeout(function() { self.postState(); }, 250);
        }
      };

      window.NovelReader = NR;
    })();
    """# + "\n"
}
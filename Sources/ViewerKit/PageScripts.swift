/// 호스트가 제공하는 웹 뷰어 페이지에 넣는 스크립트.
enum PageScripts {
    /// 페이지와 분리된 영역에서 돈다. 키를 페이지에 넣고, 키를 가로채도 되는 화면인지 앱에 알린다.
    static let keyboard = """
    (() => {
      const stage = () => document.getElementById('stage');

      // 로그인 창, 설정 창, 입력란이 열려 있으면 사용자가 로컬 컴퓨터에서 직접 타자를 쳐야 한다.
      function wantsRemoteKeys() {
        const target = stage();
        if (!target) return false;
        const login = document.getElementById('authForm');
        if (login && login.getClientRects().length > 0) return false;
        if (document.querySelector('dialog[open]')) return false;
        const active = document.activeElement;
        // #softKeyboard는 터치 기기에서 원격으로 글자를 보내는 숨은 입력란이라, 로컬 컴퓨터에서 칠 내용이 아니다.
        return !active || target.contains(active) || active.id === 'softKeyboard'
          || !active.matches('input, textarea, select, [contenteditable]');
      }

      // 연결 안내 화면(#connection)이 사라지면 원격 화면이 나온 것이다.
      function isConnected() {
        const overlay = document.getElementById('connection');
        return !!stage() && !!overlay && overlay.hidden;
      }

      // 호스트가 한/영 전환으로 알아듣는 키. macOS 호스트는 2.5.1부터 HangulMode를 받는다.
      // 상태에 버전이 없어서, 같은 버전에 생긴 stylus가 있는지로 구분한다.
      let hangulCode = '';
      async function detectHangulCode() {
        const response = await fetch('/api/status', { cache: 'no-store' }).catch(() => null);
        const host = response?.ok && await response.json().catch(() => null);
        if (!host) return;
        if (host.platform === 'macos') hangulCode = 'stylus' in host ? 'HangulMode' : '';
        else hangulCode = 'Lang1';
      }

      function forHost(stroke) {
        if (stroke.code !== 'HangulMode') return [stroke];
        const code = hangulCode || stroke.legacyCode;
        if (code) return [{ ...stroke, code }];
        if (!stroke.down) return [];
        const { mods } = stroke;
        return [
          { code: 'ControlLeft', down: true, mods: mods | 2 },
          { code: 'Space', down: true, mods: mods | 2 },
          { code: 'Space', down: false, mods: mods | 2 },
          { code: 'ControlLeft', down: false, mods },
        ];
      }

      let last = '';
      function report() {
        const state = { wantsRemoteKeys: wantsRemoteKeys(), isConnected: isConnected() };
        const key = JSON.stringify(state);
        if (key === last) return;
        last = key;
        window.webkit.messageHandlers.pageState.postMessage(state);
        if (state.isConnected) detectHangulCode();
      }
      new MutationObserver(report).observe(document, {
        subtree: true, attributes: true, attributeFilter: ['hidden', 'open'],
      });
      document.addEventListener('focusin', report);
      document.addEventListener('focusout', () => setTimeout(report));
      report();

      // 페이지가 붙여넣기 이벤트를 기다리면 true를 돌려준다.
      globalThis.sendKeys = (strokes) => {
        const target = stage();
        if (!target) return false;
        if (!target.contains(document.activeElement)) target.focus({ preventScroll: true });
        let awaitsPaste = false;
        for (const { code, down, repeat, mods } of strokes.flatMap(forHost)) {
          const untouched = target.dispatchEvent(new KeyboardEvent(down ? 'keydown' : 'keyup', {
            code, repeat,
            shiftKey: !!(mods & 1), ctrlKey: !!(mods & 2), altKey: !!(mods & 4), metaKey: !!(mods & 8),
            modifierCapsLock: !!(mods & 16),
            bubbles: true, cancelable: true, composed: true, view: window,
          }));
          if (down && code === 'KeyV' && untouched) awaitsPaste = true;
        }
        return awaitsPaste;
      };
    })();
    """

    /// 원격 디스플레이 해상도를 호스트의 API로 바꾼다. 페이지와 분리된 영역에서 돈다.
    static let resolution = """
    (() => {
      async function api(path, body) {
        const response = await fetch(path, {
          method: body ? 'POST' : 'GET',
          cache: 'no-store',
          headers: body ? { 'Content-Type': 'application/json' } : {},
          body: body && JSON.stringify(body),
        });
        const data = await response.json().catch(() => ({}));
        if (!response.ok) {
          throw Object.assign(new Error(data.error || 'HTTP ' + response.status), { status: response.status });
        }
        return data;
      }

      function shownDisplay(host) {
        const [, kind, id] = location.pathname.split('/');
        const shown = kind === 'display' && host.displays.find((d) => d.id === decodeURIComponent(id || ''));
        return shown || host.displays.find((d) => d.primary) || host.displays[0];
      }

      // Windows 호스트는 실제 픽셀 수를, macOS와 Linux 호스트는 논리 크기와 배율을 받는다.
      function modeFor(host, { width, height, scale }) {
        if (host.platform === 'windows') {
          return { width: Math.round(width * scale), height: Math.round(height * scale), hiDPI: false };
        }
        return { width, height, hiDPI: scale >= 1.5 };
      }

      function isCurrent(display, mode) {
        const factor = mode.hiDPI ? 2 : 1;
        return (display.pixelWidth || display.width) === mode.width * factor
          && (display.pixelHeight || display.height) === mode.height * factor
          && (mode.hiDPI ? display.width === mode.width : true);
      }

      const modePath = (display) => '/api/displays/' + encodeURIComponent(display.id) + '/mode';

      // sizes는 원하는 순서대로 적은 크기 목록이다.
      globalThis.matchResolution = async (sizes) => {
        const host = await api('/api/status');
        const display = shownDisplay(host);
        if (!display) return { result: 'noDisplay' };
        for (const size of display.isVirtual ? sizes.slice(0, 1) : sizes) {
          const mode = modeFor(host, size);
          if (isCurrent(display, mode)) return { result: 'matched' };
          try {
            await api(modePath(display), mode);
            return { result: 'matched' };
          } catch (error) {
            const unsupported = error.status === 400 || error.status === 422;
            if (!unsupported || display.isVirtual) return { result: 'failed', message: error.message };
          }
        }
        return { result: host.virtualDisplays === false ? 'unsupported' : 'needsVirtual' };
      };

      globalThis.useVirtualDisplay = async (size) => {
        const host = await api('/api/status');
        const existing = host.displays.find((d) => d.isVirtual);
        const mode = modeFor(host, size);
        const display = await api(existing ? modePath(existing) : '/api/displays', mode);
        location.assign('/display/' + encodeURIComponent(display.id));
      };

      globalThis.restoreResolution = async () => {
        const display = shownDisplay(await api('/api/status'));
        if (display?.canRestore) await api(modePath(display), { restore: true });
      };
    })();
    """

    /// 페이지와 같은 영역에서, 페이지 코드보다 먼저 돈다.
    static let compatibility = """
    (() => {
      // WebKit은 스크립트가 클립보드를 읽으면 '붙여넣기' 확인 단추를 띄운다. 앱이 대신 읽고 쓴다.
      const native = window.webkit.messageHandlers.clipboard;
      const bridge = {
        read: undefined,
        readText: () => native.postMessage({ action: 'read' }),
        writeText: async (text) => { await native.postMessage({ action: 'write', text: String(text) }); },
      };
      if (navigator.clipboard) {
        for (const [name, value] of Object.entries(bridge)) {
          Object.defineProperty(navigator.clipboard, name, { value, configurable: true });
        }
      } else {
        Object.defineProperty(navigator, 'clipboard', { value: bridge, configurable: true });
      }

      // WebKit은 setSelectionRange를 부른 입력란에 포커스를 준다. 호스트 페이지는 창이 뒤로 가거나 #softKeyboard가
      // 포커스를 잃을 때 이 함수를 불러서, 다른 앱에 다녀오면 포커스가 #softKeyboard에 갇힌다.
      // 그러면 붙여넣은 글자가 이 입력란에도 들어가 원격에 두 번 입력된다.
      const setSelectionRange = HTMLTextAreaElement.prototype.setSelectionRange;
      HTMLTextAreaElement.prototype.setSelectionRange = function (...args) {
        if (this.id === 'softKeyboard' && document.activeElement !== this) return;
        setSelectionRange.apply(this, args);
      };

      // WebKit에서 playout-delay 확장과 jitterBufferTarget 변경이 겹치면 영상이 멈출 수 있다.
      // 제안에서 이 확장만 빼면 호스트도 쓰지 않는다.
      const peer = window.RTCPeerConnection?.prototype;
      if (peer) {
        const createOffer = peer.createOffer;
        peer.createOffer = async function (...args) {
          const offer = await createOffer.apply(this, args);
          const sdp = offer.sdp.replace(/^a=extmap:.*\\/playout-delay.*\\r?\\n/gm, '');
          return { type: offer.type, sdp };
        };
      }
    })();
    """
}

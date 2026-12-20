(() => {
  if (window.__beatxMobileSearchInstalled) return;
  window.__beatxMobileSearchInstalled = true;
  const key = 'beatx_mobile_recent_searches';
  let history = [];
  try { history = JSON.parse(localStorage.getItem(key) || '[]'); } catch {}
  if (!Array.isArray(history)) history = [];
  history = history.filter(value => typeof value === 'string').slice(0, 10);
  let input, panel, timer, renderKey;
  function save(value) {
    const term = value.trim().slice(0, 150);
    if (!term) return;
    history = [term, ...history.filter(item => item.toLowerCase() !== term.toLowerCase())].slice(0, 10);
    try { localStorage.setItem(key, JSON.stringify(history)); } catch {}
  }
  function render() {
    if (!input?.isConnected) return;
    const nextKey = JSON.stringify([input.value, history]);
    if (nextKey === renderKey && panel?.isConnected) return;
    renderKey = nextKey;
    panel?.remove();
    panel = null;
    if (input.value.trim() || !history.length) return;
    panel = document.createElement('section');
    panel.setAttribute('aria-label', 'Recent searches');
    panel.style.cssText = 'padding:12px 0;display:flex;flex-wrap:wrap;gap:8px;position:relative';
    const title = document.createElement('strong');
    title.textContent = 'Recent searches';
    title.style.width = '100%';
    panel.append(title);
    for (const term of history) {
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = term;
      button.style.cssText = 'padding:8px 12px;border:1px solid currentColor;border-radius:16px';
      button.addEventListener('click', () => {
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, term);
        input.dispatchEvent(new Event('input', { bubbles: true }));
        input.dispatchEvent(new Event('change', { bubbles: true }));
        input.focus({ preventScroll: true });
        render();
      });
      panel.append(button);
    }
    const clear = document.createElement('button');
    clear.type = 'button';
    clear.textContent = 'Clear recent searches';
    clear.addEventListener('click', () => {
      history = [];
      try { localStorage.removeItem(key); } catch {}
      render();
    });
    panel.append(clear);
    input.parentElement.insertAdjacentElement('afterend', panel);
  }
  function connect() {
    const candidate = [...document.querySelectorAll('input[type="search"], input[placeholder*="search" i]')]
      .find(element => element.getClientRects().length && !element.disabled);
    if (candidate === input) { render(); return; }
    panel?.remove(); panel = null; renderKey = null;
    input = candidate;
    if (!input) return;
    const active = input;
    active.addEventListener('input', () => {
      clearTimeout(timer);
      timer = setTimeout(() => save(active.value), 1200);
      render();
    });
    active.addEventListener('keydown', event => {
      if (event.key === 'Enter') save(active.value);
    });
    active.focus({ preventScroll: true });
    render();
  }
  document.addEventListener('click', event => {
    const target = event.target.closest('a,button');
    if (target && (target.getAttribute('href')?.startsWith('/search') || target.textContent.trim() === 'Search')) {
      connect();
      input?.focus({ preventScroll: true });
      requestAnimationFrame(connect);
    }
  });
  new MutationObserver(connect).observe(document.body, { childList: true, subtree: true });
  connect();
})();

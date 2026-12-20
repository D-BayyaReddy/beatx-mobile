import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { JSDOM } from '../build/ui-tests/node_modules/jsdom/lib/api.js';

const dom = new JSDOM('<main><div><input placeholder="Search songs"></div></main>', {
  url: 'https://example.test/search', runScripts: 'outside-only', pretendToBeVisual: true,
});
const { window } = dom;
window.HTMLElement.prototype.getClientRects = function () { return this.isConnected ? [{}] : []; };
window.eval(await readFile(new URL('../assets/mobile_search.js', import.meta.url), 'utf8'));
const input = window.document.querySelector('input');
assert.equal(window.document.activeElement, input, 'Search should autofocus');
input.value = 'A test song';
input.dispatchEvent(new window.Event('input', { bubbles: true }));
await new Promise(resolve => setTimeout(resolve, 1300));
input.value = '';
input.dispatchEvent(new window.Event('input', { bubbles: true }));
await new Promise(resolve => setTimeout(resolve, 20));
const recent = [...window.document.querySelectorAll('button')].find(b => b.textContent === 'A test song');
assert.ok(recent, 'Recent query should appear on empty input');
recent.click();
assert.equal(input.value, 'A test song', 'Selecting a query should populate input');
input.value = '';
input.dispatchEvent(new window.Event('input', { bubbles: true }));
await new Promise(resolve => setTimeout(resolve, 20));
[...window.document.querySelectorAll('button')].find(b => b.textContent === 'Clear recent searches').click();
assert.equal(window.localStorage.getItem('beatx_mobile_recent_searches'), null);
assert.equal(window.document.querySelector('[aria-label="Recent searches"]'), null);
window.close();
console.log('PASS: Search autofocus, recent query storage, selection and clearing');

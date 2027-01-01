import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DEFAULT_ENDPOINT, PairingError, parsePairing, validateEndpoint } from '../src/pairing.js';

const TOKEN = 'AbCdEfGhIjKlMnOpQrStUvWxYz012345';

test('bare temporary token uses the default loopback endpoint', () => {
  assert.deepEqual(parsePairing(`  ${TOKEN}\n`), { url: DEFAULT_ENDPOINT, token: TOKEN });
});

test('AntiSIT pairing JSON and standard mcpServers JSON are accepted', () => {
  assert.deepEqual(parsePairing(JSON.stringify({ kind: 'antisit-mcp', v: 1, url: 'http://localhost:17653/mcp', token: TOKEN })), {
    url: DEFAULT_ENDPOINT,
    token: TOKEN,
  });
  assert.deepEqual(parsePairing(JSON.stringify({
    mcpServers: { antisit: { url: 'http://127.0.0.1:17653/mcp', headers: { Authorization: `Bearer ${TOKEN}` } } },
  })), { url: DEFAULT_ENDPOINT, token: TOKEN });
  assert.deepEqual(parsePairing(JSON.stringify({ url: 'http://127.0.0.1:17653/mcp', headers: { authorization: `bearer ${TOKEN}` } })), {
    url: DEFAULT_ENDPOINT,
    token: TOKEN,
  });
});

test('only explicit loopback HTTP /mcp endpoints are allowed', () => {
  for (const bad of [
    'https://127.0.0.1:17653/mcp',
    'http://10.0.0.2:17653/mcp',
    'http://192.168.1.5:17653/mcp',
    'http://127.0.0.1.evil.example:17653/mcp',
    'http://127.0.0.1:17653/other',
    'http://127.0.0.1:17653/mcp?x=1',
    'http://127.0.0.1:17653/mcp#fragment',
    'http://user:pass@127.0.0.1:17653/mcp',
    'http://127.0.0.1/mcp',
    'http://[::1]:17653/mcp',
  ]) {
    assert.throws(() => validateEndpoint(bad), PairingError, bad);
  }
  assert.equal(validateEndpoint('http://127.0.0.1:17653/mcp'), DEFAULT_ENDPOINT);
  assert.equal(validateEndpoint('http://localhost:17653/mcp'), DEFAULT_ENDPOINT);
});

test('empty, oversized, malformed, and unsafe clipboard content is rejected without echoing it', () => {
  assert.throws(() => parsePairing(undefined), /允许 DSH Go 读取剪贴板/);
  assert.throws(() => parsePairing('   '), /没有文字/);
  assert.throws(() => parsePairing('short'), /令牌格式不正确/);
  assert.throws(() => parsePairing(`${TOKEN} ${TOKEN}`), /令牌格式不正确/);
  assert.throws(() => parsePairing('{bad json'), /不是有效的 AntiSIT 连接配置/);
  assert.throws(() => parsePairing(JSON.stringify({ kind: 'antisit-mcp', v: 2, url: DEFAULT_ENDPOINT, token: TOKEN })), /版本不受支持/);
  assert.throws(() => parsePairing(JSON.stringify({ kind: 'antisit-mcp', v: 1, url: 'http://example.com/mcp', token: TOKEN })), /只允许连接手机本机/);
  const oversized = TOKEN + 'x'.repeat(10000);
  try {
    parsePairing(oversized);
    assert.fail('expected rejection');
  } catch (error) {
    assert.equal(error.code, 'format');
    assert.ok(!error.message.includes(TOKEN));
  }
});

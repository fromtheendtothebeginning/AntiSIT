import assert from 'node:assert/strict';
import { test } from 'node:test';
import { AntisitConnection, ConnectionError } from '../src/mcp.js';
import { parsePairing } from '../src/pairing.js';
import { startMockAntisit } from './helpers/mock-antisit.js';

const TOKEN = 'test-token-0123456789abcdef';

test('initializes the MCP session, follows pagination, and filters unrecognized writes and missing annotations', async () => {
  const mock = await startMockAntisit({ pageSize: 1 });
  try {
    const connection = await AntisitConnection.open(parsePairing(JSON.stringify({ kind: 'antisit-mcp', v: 1, url: mock.url, token: TOKEN })));
    try {
      assert.deepEqual(connection.tools.map((tool) => tool.name), ['get_timetable', 'get_ecard_bills']);
      assert.equal(connection.toolNames.has('write_like_tool'), false);
      assert.equal(connection.toolNames.has('missing_annotation'), false);
      assert.ok(connection.tools[0].inputSchema.properties.week);
      assert.ok(!JSON.stringify(connection.tools).includes(TOKEN));
      assert.ok(mock.state.requests.every((request) => !request.headers.origin));
      assert.ok(mock.state.requests.some((request) => request.headers.authorization === `Bearer ${TOKEN}`));
    } finally {
      await connection.close();
    }
  } finally {
    await mock.close();
  }
});

test('only forwards explicitly advertised writes once and reports uncertain outcomes', async () => {
  const names = ['adjust_timetable', 'recharge_electricity', 'signup_activity', 'submit_evaluation', 'add_to_grab_plan', 'install_extension'];
  const tools = names.map(name => ({
    name, inputSchema: { type: 'object' },
    annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: false },
  }));
  const mock = await startMockAntisit({ tools: [...tools, { ...tools[0], name: 'select_course' }] });
  const connection = await AntisitConnection.open({ url: mock.url, token: TOKEN });
  try {
    assert.deepEqual(connection.tools.map(t => t.name), names);
    assert.ok(connection.tools.every(t => !t.readOnly));
    await connection.call('add_to_grab_plan', { sectionRef: 'test' });
    assert.equal(mock.state.calls.length, 1);
    const before = mock.state.requests.length;
    mock.state.mode = '503';
    await assert.rejects(() => connection.call('recharge_electricity', { amount: 5 }),
      error => error.code === 'write_outcome_uncertain' && error.message.includes('禁止自动重试'));
    assert.equal(mock.state.requests.length, before + 1);
  } finally {
    await connection.close();
    await mock.close();
  }
});

test('forwards a read-only tool call with arguments and returns structured content', async () => {
  const mock = await startMockAntisit();
  const pairing = { url: mock.url, token: TOKEN };
  const connection = await AntisitConnection.open(pairing);
  try {
    const result = await connection.call('get_timetable', { week: 3 });
    assert.equal(result.isError, false);
    assert.deepEqual(result.structuredContent, { tool: 'get_timetable', args: { week: 3 }, ok: true });
    assert.deepEqual(mock.state.calls, [{ name: 'get_timetable', args: { week: 3 } }]);
  } finally {
    await connection.close();
    await mock.close();
  }
});

test('rejects tools that are not in the authorized allowlist before making a network call', async () => {
  const mock = await startMockAntisit();
  const connection = await AntisitConnection.open({ url: mock.url, token: TOKEN });
  try {
    for (const name of ['write_like_tool', 'missing_annotation', 'not_a_tool']) {
      await assert.rejects(() => connection.call(name, {}), (error) => {
        assert.ok(error instanceof ConnectionError);
        assert.equal(error.code, 'unknown_tool');
        assert.ok(!error.message.includes(TOKEN));
        return true;
      });
    }
    assert.equal(mock.state.calls.length, 0);
  } finally {
    await connection.close();
    await mock.close();
  }
});

test('preserves AntiSIT tool-level errors without dropping the session', async () => {
  const mock = await startMockAntisit();
  const connection = await AntisitConnection.open({ url: mock.url, token: TOKEN });
  try {
    mock.state.failTool.set('get_ecard_bills', 'unavailable');
    const failed = await connection.call('get_ecard_bills', {});
    assert.equal(failed.isError, true);
    assert.equal(failed.content[0].text, 'unavailable');
    const ok = await connection.call('get_timetable', {});
    assert.equal(ok.isError, false);
  } finally {
    await connection.close();
    await mock.close();
  }
});

test('maps HTTP auth/expiry failures and network refusal to clearable token-free errors', async () => {
  const mock = await startMockAntisit();
  const connection = await AntisitConnection.open({ url: mock.url, token: TOKEN });
  try {
    for (const [mode, expectedCode] of [['401', 'auth'], ['404', 'expired'], ['403', 'forbidden']]) {
      mock.state.mode = mode;
      await assert.rejects(() => connection.call('get_timetable', {}), (error) => {
        assert.ok(error instanceof ConnectionError);
        assert.equal(error.code, expectedCode);
        assert.equal(error.clear, true);
        assert.ok(!error.message.includes(TOKEN));
        return true;
      });
    }
    mock.state.mode = '429';
    await assert.rejects(() => connection.call('get_timetable', {}), (error) => {
      assert.equal(error.code, 'busy');
      assert.equal(error.clear, false);
      return true;
    });
  } finally {
    await connection.close();
  }
  const closedPort = mock.port;
  await mock.close();
  await assert.rejects(() => AntisitConnection.open({ url: `http://127.0.0.1:${closedPort}/mcp`, token: TOKEN }), (error) => {
    assert.ok(error instanceof ConnectionError);
    assert.equal(error.code, 'network');
    assert.equal(error.clear, true);
    return true;
  });
});

test('invalid tokens are rejected while pairing and never sent to the server', async () => {
  const mock = await startMockAntisit();
  try {
    assert.throws(() => parsePairing('short'), /令牌格式不正确/);
    assert.equal(mock.state.requests.length, 0);
  } finally {
    await mock.close();
  }
});

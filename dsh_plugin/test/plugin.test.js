import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { validateJsonSchemaValue } from '@deepseek-ai/dsh-tools';
import { apply } from '../src/index.js';
import { startMockAntisit } from './helpers/mock-antisit.js';

const TOKEN = 'test-token-0123456789abcdef';

function setupPlugin() {
  const tools = [];
  const actions = {};
  const ctx = {
    tools: { register: (definition) => { tools.push(definition); return () => {}; } },
    inject: (names, callback) => {
      assert.deepEqual(names, ['dshGo']);
      callback({ dshGo: { on: (id, handler) => { actions[id] = handler; } } });
    },
  };
  apply(ctx);
  return { tools, actions };
}

function pairingFor(mock, token = TOKEN) {
  return JSON.stringify({ kind: 'antisit-mcp', v: 1, url: mock.url, token });
}

const exec = { signal: new AbortController().signal };

async function connect(actions, clipboard) {
  const pending = actions['antisit-connect']({ clipboard });
  assert.equal(typeof pending.result, 'function');
  assert.ok(pending.pending.label.length <= 16);
  assert.equal(pending.pending.timeoutMs, 20000);
  return pending.result(exec.signal);
}

test('guides the model to proactively use AntiSIT for campus questions', () => {
  const { tools } = setupPlugin();
  assert.deepEqual(tools.map((tool) => tool.name), ['antisit_list_tools', 'antisit_call_tool']);
  const guidance = tools[0].guidance;
  assert.equal(guidance.section, 'tool:antisit');
  assert.equal(guidance.order, 'MCP_SERVERS');
  assert.equal(tools[1].guidance.section, guidance.section);
  assert.equal(tools[1].guidance.text, guidance.text);
  for (const phrase of ['课表', '校园卡消费', '电费', '二课', '考试', '成绩', '学业进度', '已选课程', '评教', 'antisit_list_tools', 'antisit_call_tool', '复制连接配置', '连接 AntiSIT', '不要编造', '只读']) {
    assert.ok(guidance.text.includes(phrase), `guidance missing: ${phrase}`);
  }
  for (const tool of tools) {
    for (const phrase of ['课表', '校园卡', '电费', '二课', '成绩']) {
      assert.ok(tool.description.includes(phrase), `${tool.name} description missing: ${phrase}`);
    }
    assert.match(tool.description, /不要凭记忆|不要编造/);
  }
  assert.match(tools[0].description, /先调用本工具/);
  assert.match(tools[1].description, /先.*antisit_list_tools/);
});

test('reports not connected and rejects clipboard access politely before pairing', async () => {
  const { tools, actions } = setupPlugin();
  assert.deepEqual(tools.map((tool) => tool.name), ['antisit_list_tools', 'antisit_call_tool']);
  await assert.rejects(() => tools[0].execute({}, exec), /AntiSIT 尚未连接.*复制连接配置.*连接 AntiSIT/);
  await assert.rejects(() => tools[1].execute({ name: 'get_timetable' }, exec), /AntiSIT 尚未连接.*复制连接配置.*连接 AntiSIT/);
  const result = await connect(actions, undefined);
  assert.match(result.toast, /允许 DSH Go 读取剪贴板/);
  assert.ok(result.toast.length <= 40);
});

test('pairs from clipboard, exposes only read-only tools, and proxies calls without leaking the token', async () => {
  const mock = await startMockAntisit();
  try {
    const { tools, actions } = setupPlugin();
    const connected = await connect(actions, pairingFor(mock));
    assert.deepEqual(connected, { toast: 'AntiSIT 已连接 · 2 个授权工具' });
    assert.ok(connected.toast.length <= 40);

    const list = await tools[0].execute({}, exec);
    assert.deepEqual(validateJsonSchemaValue(tools[0].output.schema, list, 'value'), []);
    assert.equal(list.connected, true);
    assert.equal(list.count, 2);
    assert.match(list.text, /get_timetable/);
    assert.match(list.text, /get_ecard_bills/);
    assert.match(list.text, /不要凭记忆回答/);
    assert.ok(!list.text.includes('write_like_tool'));
    assert.ok(!list.text.includes('missing_annotation'));
    assert.ok(!list.text.includes(TOKEN));
    assert.deepEqual(validateJsonSchemaValue(tools[1].output.schema, { isError: false, text: 'ok' }, 'value'), []);
    assert.ok(!JSON.stringify(tools[0].output.presentationMeta({}, list)).includes(TOKEN));
    assert.equal(tools[0].output.presentationMeta({}, list)['dsh-go/view'].title, 'AntiSIT 授权工具');

    const called = await tools[1].execute({ name: 'get_timetable', arguments: { week: 2 } }, exec);
    assert.equal(called.isError, false);
    assert.match(called.text, /"week": 2/);
    assert.ok(!called.text.includes(TOKEN));
    assert.deepEqual(mock.state.calls, [{ name: 'get_timetable', args: { week: 2 } }]);
    assert.ok(!JSON.stringify(tools[1].output.presentationMeta({ name: 'get_timetable' }, called)).includes(TOKEN));

    for (const name of ['write_like_tool', 'missing_annotation']) {
      await assert.rejects(() => tools[1].execute({ name, arguments: {} }, exec), /未授权此工具/);
    }
    assert.equal(mock.state.calls.length, 1);

    await assert.rejects(() => tools[1].execute({ name: 'get_timetable', arguments: [] }, exec), /arguments 必须是 JSON 对象/);

    mock.state.failTool.set('get_ecard_bills', 'unavailable');
    const failed = await tools[1].execute({ name: 'get_ecard_bills', arguments: {} }, exec);
    assert.deepEqual(failed, { isError: true, text: 'unavailable' });
    assert.ok(!JSON.stringify(failed).includes(TOKEN));

    const okAgain = await tools[1].execute({ name: 'get_timetable', arguments: {} }, exec);
    assert.equal(okAgain.isError, false);
  } finally {
    await mock.close();
  }
});

test('an invalid clipboard paste keeps an existing connection intact', async () => {
  const mock = await startMockAntisit();
  try {
    const { tools, actions } = setupPlugin();
    await connect(actions, pairingFor(mock));
    const failed = await connect(actions, 'short');
    assert.match(failed.toast, /令牌格式不正确/);
    assert.ok(failed.toast.length <= 40);
    const list = await tools[0].execute({}, exec);
    assert.equal(list.count, 2);
  } finally {
    await mock.close();
  }
});

test('an expired/rotated token drops memory state and subsequent calls explain how to re-pair', async () => {
  const mock = await startMockAntisit();
  try {
    const { tools, actions } = setupPlugin();
    await connect(actions, pairingFor(mock));
    mock.state.mode = '401';
    await assert.rejects(() => tools[1].execute({ name: 'get_timetable', arguments: {} }, exec), (error) => {
      assert.match(error.message, /令牌无效或已过期/);
      assert.ok(!error.message.includes(TOKEN));
      return true;
    });
    mock.state.mode = 'ok';
    await assert.rejects(() => tools[0].execute({}, exec), /尚未连接/);
    const repainted = await connect(actions, pairingFor(mock));
    assert.match(repainted.toast, /AntiSIT 已连接/);
    assert.equal((await tools[0].execute({}, exec)).count, 2);
  } finally {
    await mock.close();
  }
});

test('disconnect clears the in-memory connection and is idempotent', async () => {
  const mock = await startMockAntisit();
  try {
    const { tools, actions } = setupPlugin();
    assert.deepEqual(actions['antisit-disconnect']({}), { toast: 'AntiSIT 尚未连接' });
    await connect(actions, pairingFor(mock));
    assert.deepEqual(actions['antisit-disconnect']({}), { toast: '已断开 AntiSIT' });
    await assert.rejects(() => tools[0].execute({}, exec), /尚未连接/);
    assert.deepEqual(actions['antisit-disconnect']({}), { toast: 'AntiSIT 尚未连接' });
  } finally {
    await mock.close();
  }
});

test('package manifest satisfies the DSH Go native action limits', async () => {
  const pkg = JSON.parse(await readFile(new URL('../package.json', import.meta.url), 'utf8'));
  assert.equal(pkg.name, 'dsh-antisit-bridge');
  assert.equal(pkg.version, '0.3.0');
  assert.equal(pkg.dsh.bundle.patch, './cordis.patch.yml');
  assert.equal(pkg.dshGo.v, 1);
  assert.deepEqual(pkg.dshGo.wants, ['clipboard']);
  const actions = pkg.dshGo.contributes['composer.actions'];
  assert.equal(actions.length, 2);
  for (const action of actions) {
    assert.match(action.id, /^[A-Za-z0-9][A-Za-z0-9_.-]{0,39}$/);
    for (const locale of ['zh', 'en']) {
      assert.ok([...action.label[locale]].length <= 10, `${action.id} ${locale}`);
    }
  }
  assert.ok(pkg.dshGo.title.zh.length <= 24 && pkg.dshGo.title.en.length <= 24);
  assert.match(pkg.engines.dsh, /0\.3\.0/);
  assert.ok(pkg.files.includes('dist'));
});

test('zero-tool message points to the current permission page', async () => {
  const mock = await startMockAntisit({ tools: [] });
  try {
    const { tools, actions } = setupPlugin();
    await connect(actions, pairingFor(mock));
    const list = await tools[0].execute({}, exec);
    assert.equal(list.count, 0);
    assert.match(list.text, /访问权限/);
    assert.match(list.text, /重新开启连接/);
  } finally {
    await mock.close();
  }
});

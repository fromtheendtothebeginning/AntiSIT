import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport } from '@modelcontextprotocol/sdk/client/streamableHttp.js';

const CLIENT_INFO = { name: 'dsh-antisit-bridge', version: '0.3.0' };
const CONNECT_TIMEOUT_MS = 15000;
const LIST_TIMEOUT_MS = 10000;
const CALL_TIMEOUT_MS = 30000;

export class ConnectionError extends Error {
  constructor(code, message, { clear = false } = {}) {
    super(message);
    this.name = 'ConnectionError';
    this.code = code;
    this.clear = clear;
  }
}

function statusCode(error) {
  const code = Number(error?.code);
  return Number.isInteger(code) && code >= 400 && code <= 599 ? code : 0;
}

function isAbort(error) {
  return error?.name === 'AbortError' || error?.name === 'McpError' && /aborted|timeout/i.test(error.message ?? '');
}

function isNetworkFailure(error) {
  const cause = error?.cause?.code ?? error?.code;
  return error?.name === 'TypeError' && /fetch failed|network/i.test(error?.message ?? '') ||
    ['ECONNREFUSED', 'ECONNRESET', 'ECONNABORTED', 'ENOTFOUND', 'EHOSTUNREACH', 'ETIMEDOUT'].includes(cause);
}

/** Map SDK/network failures to short, token-free messages for the user and model. */
export function mapFailure(error, { connecting = false } = {}) {
  if (error instanceof ConnectionError) return error;
  const status = statusCode(error);
  if (status === 401) {
    return new ConnectionError('auth', 'AntiSIT 令牌无效或已过期，请在 AntiSIT 重新开启并复制令牌', { clear: true });
  }
  if (status === 403) {
    return new ConnectionError('forbidden', 'AntiSIT 拒绝了这次连接，请确认请求来自本机', { clear: true });
  }
  if (status === 404) {
    return new ConnectionError('expired', 'AntiSIT 服务未开启或已到期，请重新开启后台连接并复制令牌', { clear: true });
  }
  if (status === 429) {
    return new ConnectionError('busy', 'AntiSIT 正忙，请稍后再试');
  }
  if (isNetworkFailure(error)) {
    return new ConnectionError('network', '无法连接 AntiSIT，请确认手机端已开启后台模式', { clear: true });
  }
  if (isAbort(error) || error?.name === 'AbortError') {
    return new ConnectionError('timeout', 'AntiSIT 响应超时，请稍后重试');
  }
  if (error?.name === 'UnauthorizedError') {
    return new ConnectionError('auth', 'AntiSIT 令牌无效或已过期，请在 AntiSIT 重新开启并复制令牌', { clear: true });
  }
  if (connecting && error?.message) {
    // MCP initialize errors can be protocol mismatches; never include a token.
    return new ConnectionError('protocol', '无法与 AntiSIT 建立 MCP 会话，请确认 DSH Go 为最新版');
  }
  return new ConnectionError('failed', 'AntiSIT 调用失败，请稍后重试');
}

const WRITE_TOOLS = new Set([
  'adjust_timetable', 'recharge_electricity', 'signup_activity', 'submit_evaluation', 'add_to_grab_plan',
  'install_extension',
]);

function authorizedTools(tools) {
  return (tools ?? [])
    .filter((tool) => {
      if (!tool || typeof tool.name !== 'string') return false;
      const hints = tool.annotations;
      if (WRITE_TOOLS.has(tool.name)) {
        return hints?.readOnlyHint === false && hints.destructiveHint === true && hints.idempotentHint === false;
      }
      return hints?.readOnlyHint === true && hints.destructiveHint !== true;
    })
    .map((tool) => ({
      name: tool.name,
      readOnly: tool.annotations.readOnlyHint,
      description: typeof tool.description === 'string' ? tool.description : '',
      inputSchema: tool.inputSchema ?? { type: 'object' },
    }));
}

export class AntisitConnection {
  constructor(client, tools) {
    this.client = client;
    this.tools = tools;
    this.toolNames = new Set(tools.map((tool) => tool.name));
  }

  static async open(pairing, { signal } = {}) {
    const client = new Client(CLIENT_INFO, { capabilities: {} });
    const transport = new StreamableHTTPClientTransport(new URL(pairing.url), {
      requestInit: {
        headers: { Authorization: `Bearer ${pairing.token}` },
        redirect: 'error',
      },
    });
    try {
      await client.connect(transport, { signal, timeout: CONNECT_TIMEOUT_MS });
      const tools = [];
      let cursor;
      do {
        const page = await client.listTools(cursor ? { cursor } : undefined, { signal, timeout: LIST_TIMEOUT_MS });
        tools.push(...(page.tools ?? []));
        cursor = page.nextCursor;
      } while (cursor);
      return new AntisitConnection(client, authorizedTools(tools));
    } catch (error) {
      try { await transport.close(); } catch { /* already closed */ }
      throw mapFailure(error, { connecting: true });
    }
  }

  async call(name, args, { signal } = {}) {
    if (!this.toolNames.has(name)) {
      throw new ConnectionError('unknown_tool', 'AntiSIT 未授权此工具，请先调用 antisit_list_tools');
    }
    const writing = WRITE_TOOLS.has(name);
    try {
      return await this.client.callTool({ name, arguments: args }, undefined, { signal, timeout: writing ? 120000 : CALL_TIMEOUT_MS });
    } catch (error) {
      const failure = mapFailure(error);
      if (writing) {
        throw new ConnectionError('write_outcome_uncertain', '写入结果未确认，请先在 AntiSIT 或学校系统核实，禁止自动重试。', { clear: failure.clear });
      }
      throw failure;
    }
  }

  async close() {
    try { await this.client.close(); } catch { /* already closed */ }
  }
}

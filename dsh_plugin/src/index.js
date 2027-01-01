import { defineTool } from '@deepseek-ai/dsh-tools';
import { AntisitConnection, ConnectionError } from './mcp.js';
import { parsePairing, PairingError } from './pairing.js';

export const name = 'dsh-antisit-bridge';
export const inject = ['tools'];

const USER_ERROR_FALLBACK = 'AntiSIT 操作失败，请稍后重试';

function userMessage(error) {
  if (error instanceof PairingError || error instanceof ConnectionError) return error.message;
  return USER_ERROR_FALLBACK;
}

function toolCard(build) {
  return (args, value) => {
    try {
      const view = build(args, value);
      const json = JSON.stringify(view);
      if (json === undefined || Buffer.byteLength(json, 'utf8') > 8 * 1024) return {};
      return { 'dsh-go/view': JSON.parse(json) };
    } catch {
      return {};
    }
  };
}

function formatTools(tools) {
  if (tools.length === 0) {
    return 'AntiSIT 已连接，但当前会话没有授权的只读工具。请在 AntiSIT 勾选至少一个查询范围后重新开启。';
  }
  const lines = [`AntiSIT 已连接（只读），可用工具 ${tools.length} 个。`];
  for (const tool of tools) {
    lines.push('', `- ${tool.name}${tool.description ? `：${tool.description}` : ''}`);
    if (tool.inputSchema) lines.push(`  参数 schema：${JSON.stringify(tool.inputSchema)}`);
  }
  lines.push('', '调用方式：antisit_call_tool({ name, arguments })，arguments 传 JSON 对象。');
  return lines.join('\n');
}

function contentText(result) {
  const parts = Array.isArray(result?.content) ? result.content : [];
  return parts
    .filter((part) => part && part.type === 'text' && typeof part.text === 'string')
    .map((part) => part.text)
    .join('\n');
}

export function apply(ctx) {
  /** Only in-memory state; never persisted and never exposed in a tool result. */
  let state = null;
  let generation = 0;

  async function disconnect() {
    generation += 1;
    const previous = state;
    state = null;
    if (previous) await previous.connection.close();
    return previous !== null;
  }

  async function connectFromClipboard(clipboardText, signal) {
    const pairing = parsePairing(clipboardText);
    const myGeneration = ++generation;
    const candidate = await AntisitConnection.open(pairing, { signal });
    if (myGeneration !== generation) {
      await candidate.close();
      throw new ConnectionError('cancelled', '连接已取消');
    }
    const previous = state;
    state = { connection: candidate, tools: candidate.tools, url: pairing.url };
    if (previous) await previous.connection.close();
    return state;
  }

  function dropConnection(connection) {
    if (state?.connection === connection) {
      state = null;
      void connection.close();
    }
  }

  async function ensureConnection() {
    if (state) return state;
    throw new ConnectionError('not_connected', 'AntiSIT 尚未连接：请在 AntiSIT 开启后台连接，复制临时令牌，然后点击 DSH Go 输入框上方的「连接 AntiSIT」。');
  }

  ctx.tools.register(defineTool({
    name: 'antisit_list_tools',
    host: 'independent',
    description: 'List the read-only tools AntiSIT currently exposes through its phone MCP server. AntiSIT must be paired first with the "连接 AntiSIT" composer action in DSH Go. Returns tool names, descriptions, and argument schemas. Does not return the token.',
    parameters: {},
    output: {
      schema: {
        type: 'object',
        additionalProperties: false,
        properties: {
          connected: { type: 'boolean', required: true },
          count: { type: 'integer', required: true },
          text: { type: 'string', required: true },
        },
      },
      render: (_args, value) => [{ type: 'text', text: value.text }],
      presentationMeta: toolCard((_args, value) => ({
        type: 'stack',
        title: 'AntiSIT 只读工具',
        children: [
          { type: 'metric', label: '可用工具', value: value.count },
          { type: 'text', text: value.count > 0 ? '已连接手机端 AntiSIT' : '当前没有授权的只读工具', tone: 'muted' },
        ],
      })),
    },
    isConcurrencySafe: () => true,
    execute: async () => {
      const current = await ensureConnection();
      return { connected: true, count: current.tools.length, text: formatTools(current.tools) };
    },
  }));

  ctx.tools.register(defineTool({
    name: 'antisit_call_tool',
    host: 'independent',
    description: 'Call one read-only tool exposed by AntiSIT. Call antisit_list_tools first to learn the allowed tool names and their argument schemas. Requires AntiSIT to be paired through the "连接 AntiSIT" composer action in DSH Go. This bridge never exposes write operations.',
    parameters: {
      name: { type: 'string', required: true, description: 'Read-only AntiSIT tool name from antisit_list_tools.' },
      arguments: { type: 'json', description: 'Arguments object matching the tool schema. Omit when the tool takes no arguments.' },
    },
    output: {
      schema: {
        type: 'object',
        additionalProperties: false,
        properties: {
          isError: { type: 'boolean', required: true },
          text: { type: 'string', required: true },
        },
      },
      render: (_args, value) => [{ type: 'text', text: value.text }],
      presentationMeta: toolCard((args, value) => ({
        type: 'stack',
        title: `AntiSIT · ${args.name}`,
        children: [
          { type: 'metric', label: '调用结果', value: value.isError ? '返回错误' : '已完成' },
          { type: 'text', text: value.isError ? '请查看结果中的错误码' : '只读查询', tone: 'muted' },
        ],
      })),
    },
    timeoutMs: 45000,
    isConcurrencySafe: () => true,
    execute: async (args, exec) => {
      const current = await ensureConnection();
      if (args.arguments !== undefined && (args.arguments === null || typeof args.arguments !== 'object' || Array.isArray(args.arguments))) {
        throw new Error('arguments 必须是 JSON 对象');
      }
      try {
        const result = await current.connection.call(args.name, args.arguments ?? {}, { signal: exec?.signal });
        const isError = result?.isError === true;
        const text = result?.structuredContent !== undefined
          ? JSON.stringify(result.structuredContent, null, 2)
          : contentText(result);
        return { isError, text: text || (isError ? 'AntiSIT 返回了错误，但没有错误详情' : '(空结果)') };
      } catch (error) {
        if (error instanceof ConnectionError && error.clear) dropConnection(current.connection);
        throw new Error(userMessage(error));
      }
    },
  }));

  ctx.inject(['dshGo'], (ctx) => {
    ctx.dshGo.on('antisit-connect', (scope) => ({
      pending: { label: '正在连接 AntiSIT', timeoutMs: 20000 },
      result: async (signal) => {
        try {
          const next = await connectFromClipboard(scope.clipboard, signal);
          return { toast: `AntiSIT 已连接 · ${next.tools.length} 个只读工具` };
        } catch (error) {
          if (signal?.aborted) throw error;
          return { toast: userMessage(error) };
        }
      },
    }));
    ctx.dshGo.on('antisit-disconnect', () => {
      const hadConnection = state !== null;
      void disconnect();
      return { toast: hadConnection ? '已断开 AntiSIT' : 'AntiSIT 尚未连接' };
    });
  });
}

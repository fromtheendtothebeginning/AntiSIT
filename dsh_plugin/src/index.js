import { defineTool } from '@deepseek-ai/dsh-tools';
import { AntisitConnection, ConnectionError } from './mcp.js';
import { parsePairing, PairingError } from './pairing.js';

export const name = 'dsh-antisit-bridge';
export const inject = ['tools'];

const USER_ERROR_FALLBACK = 'AntiSIT 操作失败，请稍后重试';

const ANTISIT_GUIDANCE = [
  'AntiSIT 手机校园工具：',
  '- 当用户询问自己的课表/日程、校园卡消费明细、电费、二课活动与学分、考试、成绩、学业进度、已选课程、评教完成情况等上应大校园信息时，优先使用 AntiSIT 工具查询，不要凭记忆猜测或直接说无法访问。',
  '- 先调用 antisit_list_tools 查看当前已授权的工具和参数，再用 antisit_call_tool({ name, arguments }) 调用匹配的工具；可用工具会随用户授权变化。',
  '- 如果工具返回「AntiSIT 尚未连接」，请告诉用户在 AntiSIT 开启后台连接、点「复制连接配置」，再点 DSH Go 输入框上方的「连接 AntiSIT」；不要编造查询结果。',
  '- 默认只读。用户明确要求时才可请求调课、充值电费、报名活动、提交学生评教或加入待抢计划。请用户切回 AntiSIT 逐次确认，绝不自动重试或索取密码。待抢计划须由用户在抢课页启动。',
].join('\n');

const ANTISIT_GUIDANCE_SECTION = {
  section: 'tool:antisit',
  order: 'MCP_SERVERS',
  text: ANTISIT_GUIDANCE,
};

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
    return 'AntiSIT 已连接，但当前没有可用的授权工具。请在 AntiSIT 停止连接，到「访问权限」开启至少一个权限，再重新开启连接并复制连接配置。';
  }
  const lines = [`AntiSIT 已连接，可用工具 ${tools.length} 个。`];
  for (const tool of tools) {
    lines.push('', `- ${tool.readOnly ? '只读' : '写入'} ${tool.name}${tool.description ? `：${tool.description}` : ''}`);
    if (tool.inputSchema) lines.push(`  参数 schema：${JSON.stringify(tool.inputSchema)}`);
  }
  lines.push('', '调用方式：antisit_call_tool({ name, arguments })，arguments 传 JSON 对象。请按用户问题选择匹配工具，不要凭记忆回答。');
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
    throw new ConnectionError('not_connected', 'AntiSIT 尚未连接：请在 AntiSIT 开启后台连接并点「复制连接配置」，然后点击 DSH Go 输入框上方的「连接 AntiSIT」，连接后再重试。');
  }

  ctx.tools.register(defineTool({
    name: 'antisit_list_tools',
    host: 'independent',
    description: '列出 AntiSIT 手机端当前已授权的校园工具及参数 schema。AntiSIT 提供上应大课表与日程、校园卡消费明细、电费、二课活动与学分、考试、成绩、学业进度、已选课程、评教完成情况等只读数据。用户询问这些校园信息时，先调用本工具查看可用工具，再调用 antisit_call_tool；不要凭记忆回答。尚未连接时按错误提示引导用户开启 AntiSIT 后台连接并点「连接 AntiSIT」，不要编造数据。',
    guidance: ANTISIT_GUIDANCE_SECTION,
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
        title: 'AntiSIT 授权工具',
        children: [
          { type: 'metric', label: '可用工具', value: value.count },
          { type: 'text', text: value.count > 0 ? '已连接手机端 AntiSIT' : '当前没有授权工具', tone: 'muted' },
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
    description: '调用 AntiSIT 手机端已授权的校园工具（如课表、校园卡消费明细/账单、电费、二课、考试、成绩、学业进度、已选课程、评教等）。调用前先用 antisit_list_tools 获取当前工具名与参数 schema；用户询问自己的校园数据时优先使用本工具，不要凭记忆回答。写入需用户在手机确认，请勿自动重试。',
    guidance: ANTISIT_GUIDANCE_SECTION,
    parameters: {
      name: { type: 'string', required: true, description: 'AntiSIT 授权工具名，来自 antisit_list_tools 当前返回的列表。' },
      arguments: { type: 'json', description: '传给该工具的参数对象，字段与类型以 antisit_list_tools 返回的 inputSchema 为准；无参数时省略。' },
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
          { type: 'text', text: value.isError ? '请查看结果中的错误码' : '操作完成', tone: 'muted' },
        ],
      })),
    },
    timeoutMs: 130000,
    isConcurrencySafe: () => false,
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
          return { toast: `AntiSIT 已连接 · ${next.tools.length} 个授权工具` };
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

import { createServer } from 'node:http';

const READ_ONLY = { readOnlyHint: true, destructiveHint: false, idempotentHint: true };

export const DEFAULT_TOOLS = [
  {
    name: 'get_timetable',
    description: '查询课表',
    inputSchema: { type: 'object', properties: { week: { type: 'integer' } } },
    annotations: READ_ONLY,
  },
  {
    name: 'get_ecard_bills',
    description: '查询校园卡账单',
    inputSchema: { type: 'object', properties: {} },
    annotations: READ_ONLY,
  },
  {
    name: 'write_like_tool',
    description: 'must never be exposed',
    inputSchema: { type: 'object', properties: {} },
    annotations: { readOnlyHint: false, destructiveHint: true },
  },
  {
    name: 'missing_annotation',
    description: 'must never be exposed either',
    inputSchema: { type: 'object', properties: {} },
  },
];

function json(res, status, body) {
  const payload = JSON.stringify(body);
  res.writeHead(status, { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(payload) });
  res.end(payload);
}

export async function startMockAntisit(options = {}) {
  const token = options.token ?? 'test-token-0123456789abcdef';
  const state = {
    token,
    mode: 'ok',
    tools: options.tools ?? DEFAULT_TOOLS,
    pageSize: options.pageSize ?? 100,
    failTool: new Map(),
    calls: [],
    requests: [],
  };
  const server = createServer((req, res) => {
    const chunks = [];
    req.on('data', (chunk) => chunks.push(chunk));
    req.on('end', () => {
      const raw = Buffer.concat(chunks).toString('utf8');
      state.requests.push({ method: req.method, url: req.url, headers: { ...req.headers } });
      if (state.mode !== 'ok') {
        if (state.mode === '401') res.setHeader('WWW-Authenticate', 'Bearer');
        res.writeHead(Number(state.mode));
        res.end();
        return;
      }
      if (req.url !== '/mcp' || req.method !== 'POST') {
        res.writeHead(req.method === 'POST' ? 404 : 405, req.method === 'POST' ? {} : { Allow: 'POST' });
        res.end();
        return;
      }
      if (req.headers.origin !== undefined) {
        res.writeHead(403);
        res.end();
        return;
      }
      if (req.headers.authorization !== `Bearer ${state.token}`) {
        res.setHeader('WWW-Authenticate', 'Bearer');
        res.writeHead(401);
        res.end();
        return;
      }
      let message;
      try {
        message = JSON.parse(raw);
      } catch {
        res.writeHead(400);
        res.end();
        return;
      }
      if (message.id === undefined) {
        res.writeHead(202);
        res.end();
        return;
      }
      const id = message.id;
      if (message.method === 'initialize') {
        json(res, 200, {
          jsonrpc: '2.0',
          id,
          result: {
            protocolVersion: message.params?.protocolVersion ?? '2025-06-18',
            capabilities: { tools: { listChanged: false } },
            serverInfo: { name: 'mock-antisit', version: '1.0.0' },
          },
        });
        return;
      }
      if (message.method === 'ping') {
        json(res, 200, { jsonrpc: '2.0', id, result: {} });
        return;
      }
      if (message.method === 'tools/list') {
        const start = Number(String(message.params?.cursor ?? '0').replace(/^page-/, '')) || 0;
        const page = state.tools.slice(start, start + state.pageSize);
        const next = start + state.pageSize < state.tools.length ? `page-${start + state.pageSize}` : undefined;
        json(res, 200, { jsonrpc: '2.0', id, result: { tools: page, ...(next ? { nextCursor: next } : {}) } });
        return;
      }
      if (message.method === 'tools/call') {
        const name = message.params?.name;
        const args = message.params?.arguments ?? {};
        state.calls.push({ name, args });
        if (!state.tools.some((tool) => tool.name === name)) {
          json(res, 200, { jsonrpc: '2.0', id, error: { code: -32602, message: 'Unknown tool' } });
          return;
        }
        const failure = state.failTool.get(name);
        if (failure) {
          json(res, 200, { jsonrpc: '2.0', id, result: { isError: true, content: [{ type: 'text', text: failure }] } });
          return;
        }
        const value = { tool: name, args, ok: true };
        json(res, 200, {
          jsonrpc: '2.0',
          id,
          result: { content: [{ type: 'text', text: JSON.stringify(value) }], structuredContent: value, isError: false },
        });
        return;
      }
      json(res, 200, { jsonrpc: '2.0', id, error: { code: -32601, message: 'Method not found' } });
    });
  });
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const port = server.address().port;
  return {
    url: `http://127.0.0.1:${port}/mcp`,
    port,
    state,
    close: () => new Promise((resolve) => server.close(resolve)),
  };
}

import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart';

import 'antisit_client.dart';
import 'config.dart';
import 'course_gateway.dart';
import 'details.dart';
import 'models.dart';
import 'refs.dart';
import 'swap.dart';

/// 组装工具层：只做参数契约、结果脱敏和 MCP 序列化；所有域规则在独立服务内。
class CampusMcpApp {
  CampusMcpApp(
    this.config, {
    CourseApi? gateway,
    DateTime Function()? now,
    Duration planTtl = const Duration(seconds: 120),
  }) {
    final client = AntiSitClient(config);
    final api = gateway ?? CourseGateway(client);
    refs = RefStore();
    details = DetailService(api, refs);
    swap = SectionSwapService(api, refs, now: now, planTtl: planTtl);
  }

  final McpConfig config;
  late final RefStore refs;
  late final DetailService details;
  late final SectionSwapService swap;

  static const implementation = Implementation(
    name: 'antisit-campus-mcp',
    version: '0.1.0',
  );

  McpServer createServer() {
    final server = McpServer(implementation);
    _registerRead(server);
    return server;
  }

  void _registerRead(McpServer server) {
    server.registerTool(
      'get_course_details',
      description:
          '只读：从当前教务官方数据获取课程、真实教学班、教师、周次时间地点、名额和已选状态。空参数列出当前已选教学班；query 按课程名/公开代码/教师/教学班号在当前已选和可选目录中查找；courseRef 展开同课程全部教学班（含父子班可选组）；sectionRef 查看指定班并找同课程其他班。结果是短期不透明引用，绝不返回退课/选课令牌。',
      inputSchema: JsonSchema.object(
        properties: {
          'query': JsonSchema.string(
            maxLength: 80,
            description: '课程名、公开课程代码、教师或教学班号的搜索词',
          ),
          'courseRef': JsonSchema.string(description: '课程详情/搜索返回的 courseRef'),
          'sectionRef': JsonSchema.string(description: '已选或候选教学班的 sectionRef'),
          'includeSections': JsonSchema.boolean(
            description: 'query 搜索时是否立即展开匹配课程的全部教学班，默认 false',
          ),
          'page': JsonSchema.string(description: '上次返回 nextPage.page 的不透明翻页引用'),
        },
        additionalProperties: false,
      ),
      annotations: const ToolAnnotations(
        title: '读取教务课程与教学班详情',
        readOnlyHint: true,
        destructiveHint: false,
        idempotentHint: true,
        openWorldHint: true,
      ),
      callback: (args, extra) async =>
          _toolResult(await invoke('get_course_details', args), error: true),
    );

    if (!config.writesEnabled) return;
    server.registerTool(
      'preview_teaching_section_change',
      description:
          '只读预检：为同一门课、同一选课范围的已选教学班换到另一个官方教学班生成一次性确认计划。必须提供 get_course_details 返回的 courseRef/fromSectionRef/toSectionRef；目标有父子教学班时逐类提供 subClassChoices。校验同课程身份、旧班已选可退、目标未选且有余量、实际周次无冲突及子班完整。此工具绝不发送退课/选课；把结果的变化与不可回滚风险展示给用户，明确批准后才能调用 apply。',
      inputSchema: JsonSchema.object(
        properties: {
          'courseRef': JsonSchema.string(description: '同一课程的 courseRef'),
          'fromSectionRef': JsonSchema.string(
            description: '当前已选旧班的 selectedRef',
          ),
          'toSectionRef': JsonSchema.string(
            description: '目标班的 sectionRef，不能与旧班相同',
          ),
          'subClassChoices': JsonSchema.array(
            items: JsonSchema.object(
              properties: {
                'groupRef': JsonSchema.string(
                  description: '目标班某子班类别的 groupRef',
                ),
                'optionRef': JsonSchema.string(description: '该类别的 optionRef'),
              },
              required: ['groupRef', 'optionRef'],
              additionalProperties: false,
            ),
            description: '目标班含父子教学班时，每个类别恰好选一个；没有父子班时省略',
          ),
        },
        required: ['courseRef', 'fromSectionRef', 'toSectionRef'],
        additionalProperties: false,
      ),
      annotations: const ToolAnnotations(
        title: '预览换教学班（不写入）',
        readOnlyHint: true,
        destructiveHint: false,
        idempotentHint: true,
        openWorldHint: true,
      ),
      callback: (args, extra) async => _toolResult(
        await invoke('preview_teaching_section_change', args),
        error: true,
      ),
    );

    server.registerTool(
      'apply_teaching_section_change',
      description:
          '真实教务写操作，非幂等且可能不可逆：消费用户确认过的预览计划，先退旧教学班一次，再选新教学班一次，然后核实官方已选。调用前宿主必须向用户展示 preview 的 oldSection/newSection/targetSeat/safety 风险并取得明确批准；仅把 planId 和 planDigest 传给本工具。不是教务原子换班：旧班退掉后新班仍可能被占或失败，不会自动重试、不会自动选回旧班，结果不确定时只提示只读核实。计划过期或官方状态变化则零写入。',
      inputSchema: JsonSchema.object(
        properties: {
          'planId': JsonSchema.string(
            description: 'preview_teaching_section_change 返回的一次性 planId',
          ),
          'planDigest': JsonSchema.string(description: '同一预览返回的 planDigest'),
        },
        required: ['planId', 'planDigest'],
        additionalProperties: false,
      ),
      annotations: const ToolAnnotations(
        title: '执行换教学班（退旧再选新，可能不可逆）',
        readOnlyHint: false,
        destructiveHint: true,
        idempotentHint: false,
        openWorldHint: true,
      ),
      callback: (args, extra) async => _toolResult(
        await invoke('apply_teaching_section_change', args),
        error: true,
      ),
    );
  }

  CallToolResult _toolResult(Map<String, dynamic> value, {bool error = false}) {
    final bad = error && _isErrorEnvelope(value);
    return CallToolResult(
      content: [TextContent(text: jsonEncode(value))],
      structuredContent: value,
      isError: bad,
    );
  }

  bool _isErrorEnvelope(Map<String, dynamic> value) =>
      value['error'] == true || value['status'] == 'error';

  Future<Map<String, dynamic>> invoke(
    String name,
    Map<String, dynamic> args,
  ) async {
    if (name != 'get_course_details' && !config.writesEnabled) {
      return {
        'status': 'writes_disabled',
        'message': '此 MCP 服务以只读模式运行；设置环境变量后重启宿主才能预览或调课。',
      };
    }
    try {
      switch (name) {
        case 'get_course_details':
          return await details.getCourseDetails(args);
        case 'preview_teaching_section_change':
          return await swap.preview(args);
        case 'apply_teaching_section_change':
          return await swap.apply(args);
        default:
          return {
            'status': 'error',
            'error': true,
            'code': 'unknown_tool',
            'message': '未知工具。',
          };
      }
    } on CampusException catch (e) {
      return {
        'status': 'error',
        'error': true,
        'code': e.code,
        'message': e.message,
        'uncertain': e.uncertain,
      };
    } catch (_) {
      return const {
        'status': 'error',
        'error': true,
        'code': 'internal_error',
        'uncertain': true,
        'message':
            'MCP 内部处理异常；没有自动重发任何写请求。若异常发生在真实换班阶段，请先用 get_course_details 只读核实。',
      };
    }
  }
}

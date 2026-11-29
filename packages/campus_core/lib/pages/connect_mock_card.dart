import 'package:flutter/material.dart';

import '../core_text.dart';
import '../direct/mock_campus_server.dart';
import '../widgets/common.dart';

/// 本地模拟服务卡（仅 debug 构建）：没有校园网时在 App 进程内跑一套行为一致的学校系统。
class ConnectMockCard extends StatelessWidget {
  const ConnectMockCard({
    super.key,
    required this.testing,
    required this.onUseMock,
  });

  final bool testing;
  final VoidCallback onUseMock;

  @override
  Widget build(BuildContext context) {
    final mock = MockCampusServer.instance;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.science_outlined, size: 18, color: SemColors.accent),
              SizedBox(width: 6),
              Text(
                coreT('connect.mock.title'),
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            coreT('connect.mock.intro'),
            style: TextStyle(
              fontSize: 12,
              color: SemColors.textSecondary,
              height: 1.7,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: testing ? null : onUseMock,
                  child: Text(
                    mock.running
                        ? coreT('connect.mock.restart')
                        : coreT('connect.mock.use'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            mock.running
                ? coreT('connect.mock.running', [
                    mock.baseUrl,
                    MockCampusServer.studentId,
                    MockCampusServer.password,
                    MockCampusServer.payPassword,
                  ])
                : coreT('connect.mock.idle', [
                    MockCampusServer.studentId,
                    MockCampusServer.password,
                    MockCampusServer.payPassword,
                    MockCampusServer.dorm,
                  ]),
            style: TextStyle(
              fontSize: 11,
              color: SemColors.textMuted,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

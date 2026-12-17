import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:campus_core/campus_core.dart';

import '../host_text.dart';

/// GPL-3.0 协议原文二级页：离线读取随包打包的仓库根目录 LICENSE。
class GplLicensePage extends StatefulWidget {
  const GplLicensePage({super.key});

  @override
  State<GplLicensePage> createState() => _GplLicensePageState();
}

class _GplLicensePageState extends State<GplLicensePage> {
  String? _text;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final text = await rootBundle.loadString('LICENSE');
      if (!mounted) return;
      setState(() => _text = text);
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topInset = glassTopInset(context);
    final text = _text;
    return Scaffold(
      extendBodyBehindAppBar: glassTopBarEnabled,
      appBar: glassAppBar(context, title: Text(ht('about.license'))),
      body: GlassFadedBody(
        barHeight: topInset,
        child: text != null
            ? SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  4 + topInset,
                  16,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                child: SelectableText(
                  text,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.6,
                    color: SemColors.textPrimary,
                  ),
                ),
              )
            : Center(
                child: _failed
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          ht('about.licenseLoadFailed'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: SemColors.textMuted),
                        ),
                      )
                    : const CircularProgressIndicator(),
              ),
      ),
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../legal/legal_content.dart';
import '../legal/privacy_consent.dart';
import 'legal_doc_page.dart';

/// 未同意隐私政策前不进入主界面。
class PrivacyConsentGate extends StatefulWidget {
  const PrivacyConsentGate({super.key, required this.child});

  final Widget child;

  @override
  State<PrivacyConsentGate> createState() => _PrivacyConsentGateState();
}

class _PrivacyConsentGateState extends State<PrivacyConsentGate> {
  bool? _accepted;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ok = await PrivacyConsent.isAccepted();
    if (!mounted) return;
    setState(() => _accepted = ok);
  }

  Future<void> _agree() async {
    await PrivacyConsent.accept();
    if (!mounted) return;
    setState(() => _accepted = true);
  }

  void _exitApp() {
    if (Platform.isAndroid) {
      SystemNavigator.pop();
    } else {
      exit(0);
    }
  }

  void _openDoc(LegalDocKind kind) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LegalDocPage(kind: kind)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_accepted == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_accepted == true) return widget.child;

    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '欢迎使用醍醐',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: SingleChildScrollView(
                  child: Text.rich(
                    TextSpan(
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.6),
                      children: [
                        const TextSpan(
                          text:
                              '为向你提供记录、同步、提醒与 AI 辅助等服务，我们需要处理必要的个人信息，并在你授权后使用相机、麦克风、通知、定位等权限。\n\n请阅读并同意',
                        ),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: GestureDetector(
                            onTap: () => _openDoc(LegalDocKind.privacy),
                            child: Text(
                              '《${LegalContent.privacyTitle}》',
                              style: TextStyle(
                                color: theme.colorScheme.primary,
                                height: 1.6,
                              ),
                            ),
                          ),
                        ),
                        const TextSpan(text: '与'),
                        WidgetSpan(
                          alignment: PlaceholderAlignment.baseline,
                          baseline: TextBaseline.alphabetic,
                          child: GestureDetector(
                            onTap: () => _openDoc(LegalDocKind.terms),
                            child: Text(
                              '《${LegalContent.termsTitle}》',
                              style: TextStyle(
                                color: theme.colorScheme.primary,
                                height: 1.6,
                              ),
                            ),
                          ),
                        ),
                        const TextSpan(
                          text: '后开始使用。若不同意，将无法进入应用。',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _agree,
                child: const Text('同意并继续'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _exitApp,
                child: const Text('不同意并退出'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

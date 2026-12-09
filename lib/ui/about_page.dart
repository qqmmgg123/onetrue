import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../legal/legal_content.dart';
import 'legal_doc_page.dart';

class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (!mounted) return;
      setState(() => _version = '${info.version}+${info.buildNumber}');
    });
  }

  void _open(LegalDocKind kind) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LegalDocPage(kind: kind)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('关于我们')),
      body: ListView(
        children: [
          const SizedBox(height: 24),
          Center(
            child: Column(
              children: [
                const Icon(Icons.self_improvement, size: 64),
                const SizedBox(height: 12),
                Text(
                  '醍醐',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                if (_version.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _version,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text(
              '记录念头与践行，觉照他人分享的感悟。Web 与 App 数据互通。',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
            ),
          ),
          const Divider(height: 32),
          ListTile(
            title: const Text(LegalContent.privacyTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(LegalDocKind.privacy),
          ),
          const Divider(height: 1),
          ListTile(
            title: const Text(LegalContent.termsTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _open(LegalDocKind.terms),
          ),
          const Divider(height: 1),
          ListTile(
            title: const Text('ICP 备案'),
            subtitle: const Text(LegalContent.icpLicense),
            trailing: IconButton(
              tooltip: '复制',
              icon: const Icon(Icons.copy_outlined, size: 20),
              onPressed: () async {
                await Clipboard.setData(
                  const ClipboardData(text: LegalContent.icpLicense),
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制备案号')),
                );
              },
            ),
          ),
          const Divider(height: 1),
          ListTile(
            title: const Text('联系邮箱'),
            subtitle: const Text(LegalContent.supportEmail),
            trailing: IconButton(
              tooltip: '复制',
              icon: const Icon(Icons.copy_outlined, size: 20),
              onPressed: () async {
                await Clipboard.setData(
                  const ClipboardData(text: LegalContent.supportEmail),
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制邮箱')),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

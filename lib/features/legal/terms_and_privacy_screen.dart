import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../l10n/app_localizations.dart';

const _termsUrl = 'https://yachiqo-upc.github.io/spotgo-landing/terms/';
const _privacyUrl =
    'https://yachiqo-upc.github.io/spotgo-landing/privacy-policy/';
const _allowedTermsHost = 'yachiqo-upc.github.io';

Future<void> showTermsAndPrivacy(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const TermsAndPrivacyScreen()));

class TermsAndPrivacyScreen extends StatefulWidget {
  const TermsAndPrivacyScreen({super.key});

  @override
  State<TermsAndPrivacyScreen> createState() => _TermsAndPrivacyScreenState();
}

class _TermsAndPrivacyScreenState extends State<TermsAndPrivacyScreen> {
  late final WebViewController _controller;
  bool _showPrivacy = false;
  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              _showPrivacy =
                  Uri.tryParse(url)?.path.contains('/privacy-policy') == true;
              _loading = true;
              _loadFailed = false;
            });
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (error) {
            final errorHost = Uri.tryParse(error.url ?? '')?.host;
            if (error.isForMainFrame == true &&
                errorHost == _allowedTermsHost &&
                mounted) {
              setState(() {
                _loading = false;
                _loadFailed = true;
              });
            }
          },
          onNavigationRequest: _handleNavigationRequest,
        ),
      )
      ..loadRequest(Uri.parse(_termsUrl));
  }

  NavigationDecision _handleNavigationRequest(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (uri.scheme == 'https' && uri.host == _allowedTermsHost) {
      return NavigationDecision.navigate;
    }

    if (uri.scheme == 'http' ||
        uri.scheme == 'https' ||
        uri.scheme == 'mailto' ||
        uri.scheme == 'tel') {
      unawaited(_openExternalLink(uri));
    }
    return NavigationDecision.prevent;
  }

  Future<void> _openExternalLink(Uri uri) async {
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) _showLinkError();
    } on PlatformException {
      _showLinkError();
    }
  }

  void _showLinkError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('Could not open this link.'))),
    );
  }

  void _selectLegalPage(bool privacy) {
    if (privacy == _showPrivacy) return;
    setState(() {
      _showPrivacy = privacy;
      _loading = true;
      _loadFailed = false;
    });
    unawaited(
      _controller.loadRequest(Uri.parse(privacy ? _privacyUrl : _termsUrl)),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const TrText('Terms and Privacy Policy')),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: TrText('Terms')),
              ButtonSegment(value: true, label: TrText('Privacy Policy')),
            ],
            selected: {_showPrivacy},
            onSelectionChanged: (selection) =>
                _selectLegalPage(selection.single),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              if (_loadFailed)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const TrText('Could not load this legal page.'),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => _controller.loadRequest(
                            Uri.parse(_showPrivacy ? _privacyUrl : _termsUrl),
                          ),
                          child: const TrText('Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              else
                WebViewWidget(
                  key: const Key('terms-webview'),
                  controller: _controller,
                ),
              if (_loading && !_loadFailed)
                const Align(
                  alignment: Alignment.topCenter,
                  child: LinearProgressIndicator(),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

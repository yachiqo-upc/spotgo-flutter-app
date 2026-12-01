import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../l10n/app_localizations.dart';

const _termsUrl = 'https://yachiqo-upc.github.io/spotgo-landing/terms/';
const _allowedTermsHost = 'yachiqo-upc.github.io';

Future<void> showTermsAndConditions(BuildContext context) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const TermsAndConditionsScreen()),
    );

class TermsAndConditionsScreen extends StatefulWidget {
  const TermsAndConditionsScreen({super.key});

  @override
  State<TermsAndConditionsScreen> createState() =>
      _TermsAndConditionsScreenState();
}

class _TermsAndConditionsScreenState extends State<TermsAndConditionsScreen> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const TrText('Terms and Conditions')),
    body: Stack(
      children: [
        if (_loadFailed)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const TrText('Could not load Terms and Conditions.'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => _controller.reload(),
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
  );
}

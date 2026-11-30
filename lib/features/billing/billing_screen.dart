import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_layout.dart';
import '../../data/remote/spotgo_api.dart';

class BillingScreen extends StatefulWidget {
  const BillingScreen({super.key, required this.api});

  final SpotGoApi api;

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  static const _paymentsPath = '/digital-payments';
  static const _tokensPath = '/payment-tokens';
  static const _planCode = 'TENANT_MONTHLY';
  late Future<_BillingData> _data = _load();
  bool _busy = false;
  String? _error;
  String? _checkoutKey;
  String? _checkoutToken;

  Future<_BillingData> _load() async {
    final api = widget.api;
    final (quote, subscriptions, tokens, allPayments, details) = await (
      api.object('/subscriptions/plans/$_planCode/quote'),
      api.list('/subscriptions'),
      api.list(_tokensPath),
      api.list(_paymentsPath),
      api.object('/business-billing'),
    ).wait;
    final payments =
        allPayments
            .where(
              (payment) => const {
                'SUBSCRIPTION',
                'SUBSCRIPTION_ADJUSTMENT',
              }.contains(payment['operationType']),
            )
            .toList()
          ..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
    return _BillingData(quote, subscriptions, tokens, payments, details);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        _error = error is ApiException
            ? error.message
            : 'Could not complete the request. Refresh and try again.';
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _data = _load();
        });
      }
    }
  }

  String _money(Object? amount) =>
      'S/ ${num.tryParse('$amount')?.toStringAsFixed(2) ?? '—'}';

  String _date(BuildContext context, Object? value) {
    final date = DateTime.tryParse('$value');
    return date == null
        ? '—'
        : MaterialLocalizations.of(context).formatMediumDate(date.toLocal());
  }

  Future<void> _addTestCard() async {
    final reference = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const TrText('Add a test card'),
        children: [
          for (final (digits, description) in [
            ('4242', 'Approves after verification'),
            ('1111', 'Stays pending'),
            ('0000', 'Declines after verification'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'simulated-visa-$digits'),
              child: ListTile(
                title: TrText('Visa •••• $digits'),
                subtitle: TrText(description),
              ),
            ),
        ],
      ),
    );
    if (reference == null || !mounted) return;
    await _run(() async {
      final card = await widget.api.object(
        _tokensPath,
        method: 'POST',
        body: {'providerTokenRef': reference},
      );
      await widget.api.request(
        '$_tokensPath/${card['tokenId']}/default',
        method: 'PUT',
      );
    });
  }

  Future<void> _pay(Json card, Json quote) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const TrText('Pay for membership'),
        content: TrText(
          '${_money(quote['price'])} with ${card['brand']} •••• ${card['lastFour']}. This is a simulated payment.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const TrText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const TrText('Confirm payment'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      final token = card['tokenId'] as String;
      if (_checkoutKey == null || _checkoutToken != token) {
        final random = Random.secure();
        _checkoutKey = List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
        _checkoutToken = token;
      }
      final payment = await widget.api.object(
        '$_paymentsPath/subscriptions',
        method: 'POST',
        body: {
          'planCode': _planCode,
          'tokenId': token,
          'idempotencyKey': _checkoutKey,
        },
      );
      _checkoutKey = null;
      if (payment['status'] == 'INITIATED') {
        await widget.api.object(
          '$_paymentsPath/${payment['paymentId']}/process',
          method: 'POST',
        );
      }
    });
  }

  Future<void> _invoice(Json payment) async {
    try {
      final document = await widget.api.request(
        '/billing-documents',
        query: {'paymentId': payment['paymentId'] as String},
      ) as Json;
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: TrText('${document['series']}-${document['documentNumber']}'),
          content: TrText(
            '${document['legalName']}\n${_date(context, document['issuedAt'])}\n${_money(payment['amount'])} · ${document['status']}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const TrText('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: TrText(
            error is ApiException && error.status == 404
                ? 'No invoice has been issued for this payment.'
                : 'Could not load the invoice. Try again.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    return RefreshIndicator(
      onRefresh: () => _run(() async {}),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          PageContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ScreenHeader(
                  title: 'Billing & invoices',
                  subtitle: admin.facilityName,
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error case final error?)
                  TrText(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                FutureBuilder(
                  future: _data,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return Column(
                        children: [
                          const TrText('Could not load billing.'),
                          TextButton(
                            onPressed: _busy ? null : () => _run(() async {}),
                            child: const TrText('Retry'),
                          ),
                        ],
                      );
                    }
                    final data = snapshot.data;
                    if (data == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    return _sections(context, data);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sections(BuildContext context, _BillingData data) {
    final admin = AdminScope.of(context);
    final now = DateTime.now();
    final current = data.subscriptions.where((item) {
      final end = DateTime.tryParse('${item['periodEndAt']}');
      return item['endAt'] == null && (end == null || end.isAfter(now));
    }).firstOrNull;
    final cards = data.tokens
        .where((card) => card['status'] == 'ACTIVE')
        .toList();
    final defaultCard = cards
        .where((card) => card['isDefault'] == true)
        .firstOrNull;
    final checkoutPending = data.payments.any(
      (payment) =>
          payment['operationType'] == 'SUBSCRIPTION' &&
          const {
            'INITIATED',
            'PENDING',
            'RECONCILIATION_REQUIRED',
          }.contains(payment['status']),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionCard(
          children: [
            InfoRow(
              title: 'SpotGo Business',
              subtitle:
                  '${data.quote['parking_spot_count']} registered spots · ${current == null ? 'No active membership' : _membershipStatus(current)}',
              trailingWidget: TrText('${_money(data.quote['price'])} / month'),
            ),
            if (current?['periodEndAt'] case final end?)
              InfoRow(
                title: 'Current period ends',
                trailing: _date(context, end),
              ),
            if (current == null && !checkoutPending)
              FilledButton(
                onPressed: _busy || defaultCard == null
                    ? null
                    : () => _pay(defaultCard, data.quote),
                child: const TrText('Pay membership'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TrText('Payment methods', style: Theme.of(context).textTheme.titleMedium),
        SectionCard(
          children: [
            if (cards.isEmpty) const InfoRow(title: 'No payment methods'),
            for (final card in cards)
              InfoRow(
                title: '${card['brand']} •••• ${card['lastFour']}',
                subtitle: card['isDefault'] == true
                    ? 'Default payment method'
                    : 'Tap to set as default',
                trailingWidget: const Icon(Icons.credit_card),
                onTap: _busy || card['isDefault'] == true
                    ? null
                    : () => _run(() async {
                        await widget.api.request(
                          '$_tokensPath/${card['tokenId']}/default',
                          method: 'PUT',
                        );
                      }),
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _addTestCard,
              icon: const Icon(Icons.add),
              label: const TrText('Add test card'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TrText(
          'Billing information',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SectionCard(
          children: [
            InfoRow(
              title:
                  data.details['legalName'] as String? ??
                  'Business billing details',
              subtitle: data.details['ruc'] == null
                  ? 'Add your legal name, RUC and billing email'
                  : 'RUC ${data.details['ruc']} · ${data.details['email']}',
            ),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final saved = await pushAdminPage<bool>(
                        context,
                        _BillingDetailsScreen(
                          api: widget.api,
                          details: data.details,
                        ),
                      );
                      if (saved == true && mounted) await _run(() async {});
                    },
              child: const TrText('Edit billing information'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TrText(
          'Payments & invoices',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        SectionCard(
          children: [
            if (data.payments.isEmpty)
              const InfoRow(title: 'No membership payments yet'),
            for (final payment in data.payments) ...[
              InfoRow(
                title: payment['operationType'] == 'SUBSCRIPTION'
                    ? 'Monthly membership'
                    : payment['zoneName'] is String
                    ? 'Additional spots · ${payment['zoneName']}'
                    : 'Additional spots',
                subtitle:
                    '${_date(context, payment['createdAt'])} · ${_paymentStatus(payment['status'])}',
                trailingWidget: TrText(_money(payment['amount'])),
              ),
              if (payment['status'] == 'APPROVED')
                TextButton(
                  onPressed: _busy ? null : () => _invoice(payment),
                  child: const TrText('View invoice'),
                ),
              if (_paymentAction(payment['status']) case final action?)
                OutlinedButton(
                  onPressed: _busy || (action == 'retry' && defaultCard == null)
                      ? null
                      : () => _run(() async {
                          final result = await widget.api.object(
                            '$_paymentsPath/${payment['paymentId']}/$action',
                            method: 'POST',
                            body: action == 'retry'
                                ? {'tokenId': defaultCard!['tokenId']}
                                : null,
                          );
                          if (result['status'] == 'APPROVED') {
                            unawaited(admin.refreshAfterChange());
                          }
                        }),
                  child: TrText(switch (action) {
                    'process' => 'Pay now',
                    'retry' => 'Retry with default card',
                    _ => 'Check payment status',
                  }),
                ),
            ],
          ],
        ),
      ],
    );
  }

  String _paymentStatus(Object? status) => switch (status) {
    'INITIATED' => 'Awaiting payment',
    'PENDING' || 'RECONCILIATION_REQUIRED' => 'Pending confirmation',
    'APPROVED' => 'Paid',
    'REJECTED' => 'Declined',
    'CANCELLED' => 'Cancelled',
    _ => 'Unknown',
  };

  String _membershipStatus(Json membership) => switch (membership['status']) {
    'ACTIVE' => 'Active',
    'PAUSED' => 'Paused',
    'PAST_DUE' => 'Past due',
    _ => 'Unknown',
  };

  String? _paymentAction(Object? status) => switch (status) {
    'INITIATED' => 'process',
    'PENDING' || 'RECONCILIATION_REQUIRED' => 'reconcile',
    'REJECTED' => 'retry',
    _ => null,
  };
}

class _BillingData {
  const _BillingData(
    this.quote,
    this.subscriptions,
    this.tokens,
    this.payments,
    this.details,
  );
  final Json quote;
  final List<Json> subscriptions;
  final List<Json> tokens;
  final List<Json> payments;
  final Json details;
}

class _BillingDetailsScreen extends StatefulWidget {
  const _BillingDetailsScreen({required this.api, required this.details});
  final SpotGoApi api;
  final Json details;

  @override
  State<_BillingDetailsScreen> createState() => _BillingDetailsScreenState();
}

class _BillingDetailsScreenState extends State<_BillingDetailsScreen> {
  static const _fields = {
    'legalName': 'Legal name',
    'ruc': 'RUC',
    'email': 'Billing email',
    'address': 'Fiscal address',
    'district': 'District',
    'city': 'City',
  };
  final _form = GlobalKey<FormState>();
  late final _controllers = {
    for (final key in _fields.keys)
      key: TextEditingController(text: widget.details[key] as String?),
  };
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.object(
        '/business-billing',
        method: 'PUT',
        body: {
          for (final entry in _controllers.entries)
            entry.key: entry.value.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error is ApiException
              ? error.message
              : 'Could not save billing details.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const TrText('Edit billing information')),
    body: SingleChildScrollView(
      child: PageContainer(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TrText(
                'Business billing details',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              for (final entry in _fields.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextFormField(
                    controller: _controllers[entry.key],
                    enabled: !_saving,
                    decoration: InputDecoration(label: TrText(entry.value)),
                    keyboardType: switch (entry.key) {
                      'ruc' => TextInputType.number,
                      'email' => TextInputType.emailAddress,
                      _ => TextInputType.text,
                    },
                    inputFormatters: entry.key == 'ruc'
                        ? [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(11),
                          ]
                        : null,
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return 'Required';
                      if (entry.key == 'ruc' && text.length != 11) {
                        return 'Enter an 11-digit RUC';
                      }
                      if (entry.key == 'email' &&
                          !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                              .hasMatch(text)) {
                        return 'Enter a valid email';
                      }
                      return null;
                    },
                  ),
                ),
              if (_error case final error?)
                TrText(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: TrText(_saving ? 'Saving…' : 'Save billing information'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

import 'package:spotgo_mobile_app/l10n/app_localizations.dart';

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../app/admin_navigation.dart';
import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_layout.dart';
import '../../data/remote/spotgo_api.dart';
import '../shell/account_sheet.dart';

/// Formats a card number in groups that depend on the brand (Amex uses 4-6-5).
String formatCardNumber(String digits, String? brand) {
  final groups = brand == 'amex' ? const [4, 6, 5] : const [4, 4, 4, 4, 4, 4];
  final buffer = StringBuffer();
  var index = 0;
  for (final size in groups) {
    if (index >= digits.length) break;
    if (buffer.isNotEmpty) buffer.write(' ');
    final end = min(index + size, digits.length);
    buffer.write(digits.substring(index, end));
    index = end;
  }
  if (index < digits.length) {
    if (buffer.isNotEmpty) buffer.write(' ');
    buffer.write(digits.substring(index));
  }
  return buffer.toString();
}

/// Detects the brand from the leading digits. The number stays on the device.
String? detectCardBrand(String digits) {
  if (RegExp(r'^3[47]').hasMatch(digits)) return 'amex';
  if (RegExp(r'^4').hasMatch(digits)) return 'visa';
  if (RegExp(r'^(5[1-5]|2(2[2-9]|[3-6][0-9]|7[01]|720))').hasMatch(digits)) {
    return 'mastercard';
  }
  if (RegExp(r'^(6011|64[4-9]|65|622)').hasMatch(digits)) return 'discover';
  return null;
}

/// Standard Luhn checksum used by every payment card number.
bool luhnValid(String digits) {
  var sum = 0;
  var doubleDigit = false;
  for (var index = digits.length - 1; index >= 0; index--) {
    var digit = digits.codeUnitAt(index) - 48;
    if (doubleDigit) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
    doubleDigit = !doubleDigit;
  }
  return digits.isNotEmpty && sum % 10 == 0;
}

class _CardNumberFormatter extends TextInputFormatter {
  const _CardNumberFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text.replaceAll(RegExp(r'\D'), '');
    final digits = raw.length > 19 ? raw.substring(0, 19) : raw;
    final text = formatCardNumber(digits, detectCardBrand(digits));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _ExpirationFormatter extends TextInputFormatter {
  const _ExpirationFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final text = digits.length > 2
        ? '${digits.substring(0, 2)}/${digits.substring(2)}'
        : digits;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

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
    final tenant = api.tenant ?? const {};
    final contact = tenant['contactData'];
    final rules = tenant['rules'];
    final effectiveDetails = <String, dynamic>{
      'legalName': tenant['name'],
      'ruc': tenant['ruc'],
      'address': tenant['address'],
      if (contact is Map) ...{
        'email': contact['email'],
        'phone': contact['phone'],
        'website': contact['website'],
      },
      if (rules is Map) 'district': rules['district'],
      if (rules is Map) 'city': rules['city'],
      for (final entry in details.entries)
        if (entry.value != null && '${entry.value}'.trim().isNotEmpty)
          entry.key: entry.value,
    };
    return _BillingData(
      quote,
      subscriptions,
      tokens,
      payments,
      effectiveDetails,
    );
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
        final message = error is ApiException
            ? error.message
            : 'Could not complete the request. Refresh and try again.';
        setState(() => _error = message);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: TrText(message)));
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

  void _notify(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: TrText(message)));
  }

  String _money(Object? amount) =>
      'S/ ${num.tryParse('$amount')?.toStringAsFixed(2) ?? '—'}';

  String _cardLabel(Json card) => '${card['brand']} •••• ${card['lastFour']}';

  String _date(BuildContext context, Object? value) {
    final date = DateTime.tryParse('$value');
    return date == null
        ? '—'
        : MaterialLocalizations.of(context).formatMediumDate(date.toLocal());
  }

  /// Opens the real card form and refreshes the list when a card was added.
  Future<void> _addCard() async {
    final added = await pushAdminPage<bool>(
      context,
      _AddCardScreen(api: widget.api),
    );
    if (added == true && mounted) await _run(() async {});
  }

  /// Active cards that can be charged. When the profile has none, the card
  /// form is offered so the user can add one before paying.
  Future<List<Json>?> _cardsFor(List<Json> cards) async {
    if (cards.isNotEmpty) return cards;
    final add = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const TrText('No payment methods'),
        content: const TrText('Add a card before paying.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const TrText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const TrText('Add card'),
          ),
        ],
      ),
    );
    if (add != true || !mounted) return null;
    final added = await pushAdminPage<bool>(
      context,
      _AddCardScreen(api: widget.api),
    );
    if (added != true || !mounted) return null;
    await _run(() async {});
    try {
      return await _activeTokens();
    } catch (_) {
      return null;
    }
  }

  Future<List<Json>> _activeTokens() async {
    final tokens = await widget.api.list(_tokensPath);
    return tokens.where((token) => token['status'] == 'ACTIVE').toList();
  }

  /// Asks which card to use, preselecting [preferred] or the default card.
  Future<Json?> _chooseCard(List<Json> cards, {Json? preferred}) {
    var selected =
        preferred ??
        cards.firstWhere(
          (card) => card['isDefault'] == true,
          orElse: () => cards.first,
        );
    return showDialog<Json>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const TrText('Choose a card'),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final card in cards)
                  InkWell(
                    onTap: () => setDialogState(() => selected = card),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            selected['tokenId'] == card['tokenId']
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 20,
                            color: AppColors.textPrimary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _cardLabel(card),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  _cardSubtitle(card),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const TrText('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected),
              child: const TrText('Continue'),
            ),
          ],
        ),
      ),
    );
  }

  String _cardSubtitle(Json card) {
    if (card['isDefault'] == true) {
      return context.tr('Default payment method');
    }
    final month = card['expirationMonth'];
    final year = card['expirationYear'];
    return month == null || year == null ? '' : '$month/$year';
  }

  /// Second step of every charge: shows the amount and the chosen card.
  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    String? note,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr(title)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            if (note != null) ...[
              const SizedBox(height: 12),
              Text(
                context.tr(note),
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const TrText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr(confirmLabel)),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Asks for the card, confirms the amount, then creates and processes the
  /// subscription payment.
  Future<void> _pay(Json quote, List<Json> cards) async {
    final usable = await _cardsFor(cards);
    if (usable == null || !mounted) return;
    final card = await _chooseCard(usable);
    if (card == null || !mounted) return;
    final confirmed = await _confirm(
      title: 'Pay for membership',
      message: context.tr(
        'Pay ${_money(quote['price'])} for SpotGo Business with ${_cardLabel(card)}?',
      ),
      confirmLabel: 'Confirm payment',
      note: 'This is a simulated payment.',
    );
    if (!confirmed || !mounted) return;
    final token = card['tokenId'] as String;
    await _run(() async {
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
        await _settle(
          await widget.api.object(
            '$_paymentsPath/${payment['paymentId']}/process',
            method: 'POST',
          ),
        );
      }
    });
  }

  /// Retries a declined payment with the card the user picks and confirms.
  Future<void> _retry(Json payment, List<Json> cards) async {
    final usable = await _cardsFor(cards);
    if (usable == null || !mounted) return;
    Json? preferred;
    for (final card in usable) {
      if (card['tokenId'] == payment['tokenId']) {
        preferred = card;
        break;
      }
    }
    final card = await _chooseCard(usable, preferred: preferred);
    if (card == null || !mounted) return;
    final confirmed = await _confirm(
      title: 'Confirm retry',
      message: context.tr(
        'Retry the payment of ${_money(payment['amount'])} with ${_cardLabel(card)}?',
      ),
      confirmLabel: 'Retry',
    );
    if (!confirmed || !mounted) return;
    await _charge(
      () => widget.api.object(
        '$_paymentsPath/${payment['paymentId']}/retry',
        method: 'POST',
        body: {'tokenId': card['tokenId']},
      ),
    );
  }

  /// The provider answers asynchronously: reconcile a charge that is still
  /// pending so the row shows Paid or Declined without another tap.
  Future<Json> _settle(Json payment) async {
    if (payment['status'] != 'PENDING') return payment;
    return widget.api.object(
      '$_paymentsPath/${payment['paymentId']}/reconcile',
      method: 'POST',
    );
  }

  /// Runs a charge and refreshes the state that depends on an approval.
  Future<void> _charge(Future<Json> Function() charge) async {
    final admin = AdminScope.of(context);
    await _run(() async {
      final result = await _settle(await charge());
      if (result['status'] == 'APPROVED') {
        unawaited(admin.refreshAfterChange());
      }
    });
  }

  /// Resolves a payment that is still waiting for the provider.
  Future<void> _reconcile(Json payment) async {
    final admin = AdminScope.of(context);
    await _run(() async {
      final result = await widget.api.object(
        '$_paymentsPath/${payment['paymentId']}/reconcile',
        method: 'POST',
      );
      if (result['status'] == 'APPROVED') {
        unawaited(admin.refreshAfterChange());
      }
    });
  }

  /// Pays a payment that was created but never charged, asking which card to
  /// use. The backend only lets a retry replace the card of a payment.
  Future<void> _processPayment(Json payment, List<Json> cards) async {
    final usable = await _cardsFor(cards);
    if (usable == null || !mounted) return;
    Json? preferred;
    for (final card in usable) {
      if (card['tokenId'] == payment['tokenId']) {
        preferred = card;
        break;
      }
    }
    final card = await _chooseCard(usable, preferred: preferred);
    if (card == null || !mounted) return;
    final confirmed = await _confirm(
      title: 'Pay for membership',
      message: context.tr(
        'Pay ${_money(payment['amount'])} for SpotGo Business with ${_cardLabel(card)}?',
      ),
      confirmLabel: 'Confirm payment',
      note: 'This is a simulated payment.',
    );
    if (!confirmed || !mounted) return;
    final sameCard = card['tokenId'] == payment['tokenId'];
    await _charge(() {
      if (sameCard) {
        return widget.api.object(
          '$_paymentsPath/${payment['paymentId']}/process',
          method: 'POST',
        );
      }
      return widget.api.object(
        '$_paymentsPath/${payment['paymentId']}/retry',
        method: 'POST',
        body: {'tokenId': card['tokenId']},
      );
    });
  }

  /// Asks for a card, confirms the deletion and revokes the token.
  Future<void> _deleteCard(Json card) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        icon: const Icon(
          Icons.credit_card_off_outlined,
          color: AppColors.danger,
        ),
        title: const TrText('Delete card'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _cardLabel(card),
              style: Theme.of(dialog).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const TrText(
              'Remove this card from your payment methods?',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(dialog),
            child: const TrText('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: AppColors.onPrimary,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: const TrText('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      await widget.api.request(
        '$_tokensPath/${card['tokenId']}',
        method: 'DELETE',
      );
    });
  }

  /// Dispatches the action offered next to a payment row.
  Future<void> _paymentRowAction(
    Json payment,
    String action,
    List<Json> cards,
  ) {
    return switch (action) {
      'retry' => _retry(payment, cards),
      'process' => _processPayment(payment, cards),
      _ => _reconcile(payment),
    };
  }

  /// Generates the billing document as a PDF with its full detail and hands
  /// it to the system so the user can save or share it.
  Future<void> _invoice(Json payment, _BillingData data) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final document = await widget.api.request(
        '/billing-documents',
        query: {'paymentId': payment['paymentId'] as String},
      ) as Json;
      if (!mounted) return;
      final subject = context.tr('Billing & invoices');
      final pdf = pw.Document();
      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(36),
          build: (_) => _invoiceContent(document, payment, data),
        ),
      );
      final bytes = await pdf.save();
      final series = '${document['series']}-${document['documentNumber']}';
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'comprobante-${_fileSafe(series)}.pdf',
        subject: subject,
      );
    } on ApiException catch (error) {
      if (mounted) {
        _notify(
          error.status == 404
              ? 'No invoice has been issued for this payment.'
              : 'Could not load the invoice. Try again.',
        );
      }
    } catch (_) {
      if (mounted) _notify('The PDF could not be created.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fileSafe(String value) => value.replaceAll(RegExp(r'[^\w-]+'), '-');

  /// Bordered two column table with a title bar, used by every PDF section.
  pw.Widget _pdfSection(String title, List<(String, String)> rows) {
    final border = pw.TableBorder.all(color: PdfColors.grey400);
    const labelStyle = pw.TextStyle(
      fontSize: 10,
      fontWeight: pw.FontWeight.bold,
    );
    const valueStyle = pw.TextStyle(fontSize: 10);
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: const pw.BoxDecoration(color: PdfColors.grey200),
          child: pw.Text(title, style: labelStyle),
        ),
        pw.Table(
          border: border,
          columnWidths: {0: pw.FlexColumnWidth(2), 1: pw.FlexColumnWidth(3)},
          children: [
            for (final (label, value) in rows)
              pw.TableRow(
                children: [
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text(label, style: labelStyle),
                  ),
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(6),
                    child: pw.Text(value, style: valueStyle),
                  ),
                ],
              ),
          ],
        ),
        pw.SizedBox(height: 10),
      ],
    );
  }

  /// Issuer, buyer, payment, membership and totals of the billing document.
  List<pw.Widget> _invoiceContent(
    Json document,
    Json payment,
    _BillingData data,
  ) {
    final details = data.details;
    final quote = data.quote;
    final tax = document['taxData'];
    final taxMap = tax is Map ? tax : const <String, Object?>{};
    final type = document['documentType'] == 'ELECTRONIC_INVOICE'
        ? context.tr('Electronic invoice')
        : context.tr('Electronic receipt');
    final docStatus = document['status'] == 'VOID'
        ? context.tr('Void')
        : context.tr('Issued');
    final address = [
      '${details['address'] ?? ''}',
      '${details['district'] ?? ''}',
      '${details['city'] ?? ''}',
    ].where((part) => part.trim().isNotEmpty).join(', ');
    final now = DateTime.now();
    final current = data.subscriptions.where((item) {
      final end = DateTime.tryParse('${item['periodEndAt']}');
      return item['endAt'] == null && (end == null || end.isAfter(now));
    }).firstOrNull;
    final series = '${document['series']}-${document['documentNumber']}';
    final operation = payment['operationType'] == 'SUBSCRIPTION'
        ? context.tr('Monthly membership')
        : context.tr('Additional spots');
    final approvedAt = payment['approvedAt'] == null
        ? '—'
        : _date(context, payment['approvedAt']);
    final months = '${quote['billing_period_months'] ?? 1}';
    final periodUnit = '${quote['billing_period_months'] ?? 1}' == '1'
        ? context.tr('month')
        : context.tr('months');
    const bold = pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold);

    return [
      pw.Text(
        context.tr('Billing document'),
        style: const pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
      ),
      pw.SizedBox(height: 2),
      pw.Text(
        'SpotGo Business · $series',
        style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
      ),
      pw.SizedBox(height: 12),
      _pdfSection(context.tr('Document'), [
        (context.tr('Document type'), type),
        (context.tr('Series and number'), series),
        (context.tr('Status'), docStatus),
        (context.tr('Issue date'), _date(context, document['issuedAt'])),
        (context.tr('Document ID'), '${document['documentId']}'),
      ]),
      _pdfSection(context.tr('Issuer'), [
        (context.tr('Legal name'), '${document['legalName'] ?? ''}'),
        (
          context.tr('Tax identification'),
          '${taxMap['document_type'] ?? ''} ${taxMap['document_number'] ?? ''}'
              .trim(),
        ),
      ]),
      _pdfSection(context.tr('Bill to'), [
        (context.tr('Legal name'), '${details['legalName'] ?? ''}'),
        (context.tr('RUC'), '${details['ruc'] ?? ''}'),
        (context.tr('Billing email'), '${details['email'] ?? ''}'),
        (context.tr('Fiscal address'), address),
      ]),
      _pdfSection(context.tr('Payment'), [
        (context.tr('Operation'), operation),
        (context.tr('Payment reference'), '${payment['paymentId']}'),
        (context.tr('Date'), _date(context, payment['createdAt'])),
        (context.tr('Status'), context.tr(_paymentStatus(payment['status']))),
        (context.tr('Approved at'), approvedAt),
        (context.tr('Currency'), '${payment['currency'] ?? ''}'),
        (context.tr('Amount'), _money(payment['amount'])),
      ]),
      _pdfSection(context.tr('Membership'), [
        (context.tr('Plan'), 'SpotGo Business'),
        (context.tr('Monthly price'), _money(quote['price'])),
        (
          context.tr('Registered spots'),
          '${quote['parking_spot_count'] ?? ''}',
        ),
        (context.tr('Billing period'), '$months $periodUnit'),
        (
          context.tr('Current period'),
          current == null
              ? '—'
              : '${_date(context, current['startAt'])} – ${_date(context, current['periodEndAt'])}',
        ),
      ]),
      pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(8),
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(context.tr('Total'), style: bold),
            pw.Text(_money(payment['amount']), style: bold),
          ],
        ),
      ),
      pw.SizedBox(height: 14),
      pw.Text(
        context.tr(
          'Generated by SpotGo. This document does not imply tax authorization.',
        ),
        style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
      ),
    ];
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
                  onProfileTap: () => showAccountSheet(context),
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
    final now = DateTime.now();
    final current = data.subscriptions.where((item) {
      final end = DateTime.tryParse('${item['periodEndAt']}');
      return item['endAt'] == null && (end == null || end.isAfter(now));
    }).firstOrNull;
    final cards = data.tokens
        .where((card) => card['status'] == 'ACTIVE')
        .toList();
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
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                '${context.tr('Base monthly fee')} ${_money(data.quote['app_usage_price'] ?? 30)} '
                '+ ${_money(data.quote['price_per_iot_device'] ?? 1)} '
                '${context.tr('per registered spot across all floors')}.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (current?['periodEndAt'] case final end?)
              InfoRow(
                title: 'Current period ends',
                trailing: _date(context, end),
              ),
            if (current == null && !checkoutPending)
              FilledButton(
                onPressed: _busy ? null : () => _pay(data.quote, cards),
                child: const TrText('Pay membership'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TrText(
          'Payment methods',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        SectionCard(
          children: [
            if (cards.isEmpty) const InfoRow(title: 'No payment methods'),
            for (final card in cards)
              Row(
                children: [
                  Expanded(
                    child: InfoRow(
                      title: '${card['brand']} •••• ${card['lastFour']}',
                      subtitle: card['isDefault'] == true
                          ? context.tr('Default payment method')
                          : context.tr('Tap to set as default'),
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
                  ),
                  IconButton(
                    tooltip: context.tr('Delete'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: _busy ? null : () => _deleteCard(card),
                  ),
                ],
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _addCard,
              icon: const Icon(Icons.add),
              label: const TrText('Add card'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TrText(
          'Billing information',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        SectionCard(
          children: [
            InfoRow(
              title:
                  data.details['legalName'] as String? ??
                  'Business billing details',
              subtitle: data.details['ruc'] == null
                  ? 'RUC pending registration'
                  : [
                      'RUC ${data.details['ruc']}',
                      if (data.details['email'] case final String email) email,
                    ].join(' · '),
            ),
            for (final (key, label) in [
              ('address', 'Fiscal address'),
              ('district', 'District'),
              ('city', 'City'),
              ('phone', 'Contact phone'),
              ('website', 'Parking website'),
            ])
              if (data.details[key] case final String value)
                InfoRow(title: label, subtitle: value),
            const SizedBox(height: 8),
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
        const SizedBox(height: 8),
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
                    '${_date(context, payment['createdAt'])} · ${context.tr(_paymentStatus(payment['status']))}',
                trailingWidget: TrText(_money(payment['amount'])),
              ),
              if (payment['status'] == 'APPROVED')
                TextButton(
                  onPressed: _busy ? null : () => _invoice(payment, data),
                  child: const TrText('View invoice'),
                ),
              if (_paymentAction(payment['status']) case final action?)
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _paymentRowAction(payment, action, cards),
                  child: TrText(switch (action) {
                    'process' => 'Pay now',
                    'retry' => 'Retry payment',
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

/// Collects a real card and registers a tokenized reference with SpotGo.
///
/// The number, expiry and security code are validated on the device and never
/// leave it: only `simulated-{brand}-{last4}` is sent to the backend, which is
/// the reference format the SpotGo payment simulator accepts.
class _AddCardScreen extends StatefulWidget {
  const _AddCardScreen({required this.api});

  final SpotGoApi api;

  @override
  State<_AddCardScreen> createState() => _AddCardScreenState();
}

class _AddCardScreenState extends State<_AddCardScreen> {
  static const _tokensPath = '/payment-tokens';
  final _form = GlobalKey<FormState>();
  final _holder = TextEditingController();
  final _number = TextEditingController();
  final _expiration = TextEditingController();
  final _securityCode = TextEditingController();
  bool _saving = false;
  String? _error;
  String? _brand;

  @override
  void dispose() {
    for (final controller in [_holder, _number, _expiration, _securityCode]) {
      controller.dispose();
    }
    super.dispose();
  }

  String get _digits => _number.text.replaceAll(RegExp(r'\D'), '');

  String? _validateHolder(String? value) {
    final text = value?.trim() ?? '';
    final valid =
        text.length >= 3 &&
        RegExp(r"^[A-Za-zÁÉÍÓÚÑáéíóúñ][A-Za-zÁÉÍÓÚÑáéíóúñ .'-]*$")
            .hasMatch(text);
    return valid ? null : context.tr('Enter the cardholder name.');
  }

  String? _validateNumber(String? value) {
    final digits = _digits;
    if (digits.length < 13 || digits.length > 19) {
      return context.tr('Enter a valid card number.');
    }
    if (detectCardBrand(digits) == null) {
      return context.tr('Use a Visa, Mastercard, Amex or Discover card.');
    }
    if (!luhnValid(digits)) {
      return context.tr('Enter a valid card number.');
    }
    return null;
  }

  String? _validateExpiration(String? value) {
    final digits = _expiration.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 4) {
      return context.tr('Enter a valid expiration date.');
    }
    final month = int.tryParse(digits.substring(0, 2)) ?? 0;
    final year = 2000 + (int.tryParse(digits.substring(2)) ?? -1);
    if (month < 1 || month > 12) {
      return context.tr('Enter a valid expiration date.');
    }
    final now = DateTime.now();
    if (year < now.year || (year == now.year && month < now.month)) {
      return context.tr('This card has expired.');
    }
    return null;
  }

  String? _validateSecurityCode(String? value) {
    final code = _securityCode.text.replaceAll(RegExp(r'\D'), '');
    final expected = detectCardBrand(_digits) == 'amex' ? 4 : 3;
    return code.length == expected
        ? null
        : context.tr('Enter a valid security code.');
  }

  Future<void> _save() async {
    if (_saving || !(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final digits = _digits;
      final brand = detectCardBrand(digits)!;
      final lastFour = digits.substring(digits.length - 4);
      final token = await widget.api.object(
        _tokensPath,
        method: 'POST',
        body: {'providerTokenRef': 'simulated-$brand-$lastFour'},
      );
      final tokenId = token['tokenId'];
      if (tokenId is String && tokenId.isNotEmpty) {
        await widget.api.request(
          '$_tokensPath/$tokenId/default',
          method: 'PUT',
        );
      }
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: TrText('Card added.')));
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is ApiException
            ? error.message
            : 'This payment method was not added.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const TrText('Add card')),
    body: SingleChildScrollView(
      child: PageContainer(
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TrText(
                'The card is validated on this device. Only a tokenized reference is registered; the card number and security code are never sent to the server.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextFormField(
                  controller: _holder,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    label: TrText('Cardholder name'),
                  ),
                  validator: _validateHolder,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextFormField(
                  controller: _number,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    label: const TrText('Card number'),
                    suffixText: _brand?.toUpperCase(),
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    const _CardNumberFormatter(),
                  ],
                  onChanged: (_) {
                    final brand = detectCardBrand(_digits);
                    if (brand != _brand) {
                      setState(() => _brand = brand);
                    }
                  },
                  validator: _validateNumber,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextFormField(
                  controller: _expiration,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    label: TrText('Expiration (MM/YY)'),
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                    const _ExpirationFormatter(),
                  ],
                  validator: _validateExpiration,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TextFormField(
                  controller: _securityCode,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    label: TrText('Security code'),
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  validator: _validateSecurityCode,
                ),
              ),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TrText(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: TrText(_saving ? 'Saving…' : 'Save card'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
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
            if (entry.key != 'ruc') entry.key: entry.value.text.trim(),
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
                    enabled: !_saving && entry.key != 'ruc',
                    style: entry.key == 'ruc'
                        ? const TextStyle(color: AppColors.textSecondary)
                        : null,
                    decoration: InputDecoration(
                      label: TrText(entry.value),
                      hint: entry.key == 'ruc'
                          ? const TrText('RUC pending registration')
                          : null,
                      suffixIcon: entry.key == 'ruc'
                          ? const Icon(Icons.lock_outline)
                          : null,
                    ),
                    keyboardType: switch (entry.key) {
                      'email' => TextInputType.emailAddress,
                      _ => TextInputType.text,
                    },
                    validator: (value) {
                      if (entry.key == 'ruc') return null;
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return context.tr('Required');
                      if (entry.key == 'email' &&
                          !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                              .hasMatch(text)) {
                        return context.tr('Enter a valid email');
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

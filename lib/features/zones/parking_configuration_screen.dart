import 'package:spotgo_mobile_app/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/section_tabs.dart';
import '../../domain/parking_rules.dart';

class ParkingConfigurationScreen extends StatefulWidget {
  const ParkingConfigurationScreen({super.key});

  @override
  State<ParkingConfigurationScreen> createState() =>
      _ParkingConfigurationScreenState();
}

class _ParkingConfigurationScreenState
    extends State<ParkingConfigurationScreen> {
  final _form = GlobalKey<FormState>();
  final _address = TextEditingController();
  final _district = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _website = TextEditingController();
  final _price = TextEditingController();
  final _minutes = TextEditingController();
  final _ruleText = TextEditingController();
  List<String> _rules = [];
  int? _editingRule;
  bool _savingRule = false;
  String? _ruleError;
  int _opens = 0;
  int _closes = 1439;
  bool _loading = true;
  bool _loaded = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    for (final field in [
      _address,
      _district,
      _email,
      _phone,
      _website,
      _price,
      _minutes,
      _ruleText,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final repository = AdminScope.of(context).liveParking!;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final configuration = await repository.parkingConfiguration();
      if (!mounted) return;
      _address.text = configuration.address;
      _district.text = configuration.district;
      final contact = repository.parkingContact;
      _email.text = contact['email'] as String? ?? '';
      _phone.text = contact['phone'] as String? ?? '';
      final website = (contact['website'] as String? ?? '').trim();
      // The API also stores website addresses without a scheme.
      _website.text = website.isEmpty || website.contains('://')
          ? website
          : 'https://$website';
      _price.text = configuration.price.toStringAsFixed(2);
      _minutes.text = '${configuration.minutes}';
      setState(() {
        _opens = configuration.opens;
        _closes = configuration.closes;
        _rules = repository.parkingRules;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load parking configuration.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  TimeOfDay _time(int minutes) =>
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

  Future<void> _pickTime(bool opening) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time(opening ? _opens : _closes),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final minutes = picked.hour * 60 + picked.minute;
      if (opening) {
        _opens = minutes;
      } else {
        _closes = minutes;
      }
    });
  }

  Widget _timeSetting(String label, int minutes, bool opening) => Card(
    margin: EdgeInsets.zero,
    child: ListTile(
      dense: true,
      title: TrText(label, style: Theme.of(context).textTheme.labelMedium),
      subtitle: TrText(
        _time(minutes).format(context),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      trailing: const Icon(Icons.schedule_outlined, size: 18),
      onTap: _saving ? null : () => _pickTime(opening),
    ),
  );

  Future<void> _save() async {
    if (_saving || _savingRule || !_form.currentState!.validate()) return;
    if (_opens >= _closes) {
      setState(() => _error = 'Closing time must be after opening time.');
      return;
    }
    final admin = AdminScope.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await admin.liveParking!.saveParkingConfiguration(
        email: _email.text.trim(),
        phone: _phone.text.trim(),
        website: _website.text.trim(),
        opens: _opens,
        closes: _closes,
        price: double.parse(_price.text.trim().replaceAll(',', '.')),
        minutes: int.parse(_minutes.text.trim()),
      );
      await admin.refreshAfterChange();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: TrText('Parking configuration saved')),
      );
      Navigator.of(context).pop();
    } on ParkingRuleException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save parking configuration.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _editRule(int index) {
    _ruleText.text = index == _rules.length ? '' : _rules[index];
    setState(() {
      _editingRule = index;
      _ruleError = null;
    });
  }

  Future<void> _saveRule() async {
    final index = _editingRule;
    final text = _ruleText.text.trim();
    if (index == null || _savingRule || _saving) return;
    if (text.isEmpty) {
      setState(() => _ruleError = 'Enter a rule.');
      return;
    }
    final repository = AdminScope.of(context).liveParking!;
    final updated = [..._rules];
    if (index == updated.length) {
      updated.add(text);
    } else {
      updated[index] = text;
    }
    setState(() {
      _savingRule = true;
      _ruleError = null;
    });
    try {
      await repository.saveParkingRules(updated);
      if (!mounted) return;
      setState(() {
        _rules = repository.parkingRules;
        _editingRule = null;
      });
    } on ParkingRuleException catch (error) {
      if (mounted) setState(() => _ruleError = error.message);
    } catch (_) {
      if (mounted) setState(() => _ruleError = 'Could not save the rule.');
    } finally {
      if (mounted) setState(() => _savingRule = false);
    }
  }

  Widget _rulesPage() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      for (var index = 0; index <= _rules.length; index++)
        if (index < _rules.length || _editingRule == index)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TrText(
                            'Rule ${index + 1}',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        if (_editingRule != index)
                          TextButton(
                            onPressed: _editingRule == null && !_saving
                                ? () => _editRule(index)
                                : null,
                            child: const TrText('Edit'),
                          ),
                      ],
                    ),
                    if (_editingRule == index) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: _ruleText,
                        enabled: !_savingRule,
                        minLines: 2,
                        maxLines: 6,
                        maxLength: 500,
                        buildCounter: (
                          _, {
                          required currentLength,
                          required isFocused,
                          required maxLength,
                        }) => null,
                        decoration: const InputDecoration(
                          label: TrText('Rule text'),
                        ),
                      ),
                      if (_ruleError case final message?)
                        NoticeCard(message: message),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: _savingRule
                                ? null
                                : () => setState(() => _editingRule = null),
                            child: const TrText('Cancel'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(88, 42),
                            ),
                            onPressed: _savingRule ? null : _saveRule,
                            child: TrText(_savingRule ? 'Saving…' : 'Save'),
                          ),
                        ],
                      ),
                    ] else
                      Text(_rules[index]),
                  ],
                ),
              ),
            ),
          ),
      OutlinedButton.icon(
        onPressed: _editingRule == null && !_saving
            ? () => _editRule(_rules.length)
            : null,
        icon: const Icon(Icons.add),
        label: const TrText('Add rule'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const TrText('Parking configuration'),
        bottom: _loaded ? const SectionTabs(['General', 'Rules']) : null,
      ),
      body: SafeArea(
        child: _loaded && !_loading
            ? TabBarView(children: [_generalPage(), _rulesPage()])
            : _generalPage(),
      ),
    ),
  );

  Widget _generalPage() => _loading
      ? const Center(child: CircularProgressIndicator())
      : Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!_loaded) ...[
                NoticeCard(message: _error ?? 'Could not load configuration.'),
                TextButton(onPressed: _load, child: const TrText('Retry')),
              ] else ...[
                TrText(
                  AdminScope.of(context).facilityName,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                const TrText('These settings apply to every floor.'),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _address,
                  enabled: false,
                  style: const TextStyle(color: AppColors.textSecondary),
                  decoration: const InputDecoration(
                    label: TrText('Address'),
                    suffixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _district,
                  enabled: false,
                  style: const TextStyle(color: AppColors.textSecondary),
                  decoration: const InputDecoration(
                    label: TrText('District'),
                    suffixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 20),
                TrText(
                  'Parking contact details',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                for (final (label, controller, keyboard) in [
                  ('Email', _email, TextInputType.emailAddress),
                  ('Contact phone', _phone, TextInputType.phone),
                  ('Parking website', _website, TextInputType.url),
                ])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextFormField(
                      controller: controller,
                      enabled: !_saving,
                      keyboardType: keyboard,
                      decoration: InputDecoration(label: TrText(label)),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) return null;
                        if (controller == _email &&
                            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(text)) {
                          return context.tr('Enter a valid email');
                        }
                        if (controller == _website) {
                          final url = Uri.tryParse(text);
                          if (url == null ||
                              url.host.isEmpty ||
                              url.userInfo.isNotEmpty ||
                              (url.scheme != 'http' && url.scheme != 'https')) {
                            return context.tr(
                              'Website must be an HTTP or HTTPS URL.',
                            );
                          }
                        }
                        return null;
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: _timeSetting('Opens', _opens, true)),
                    const SizedBox(width: 8),
                    Expanded(child: _timeSetting('Closes', _closes, false)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _price,
                        enabled: !_saving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          label: TrText('Price per fraction'),
                          prefixText: 'S/ ',
                        ),
                        validator: (value) =>
                            RegExp(r'^\d{1,10}([.,]\d{1,2})?$')
                                .hasMatch(value!.trim())
                            ? null
                            : 'Enter an amount in soles',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _minutes,
                        enabled: !_saving,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          label: TrText('Billing fraction'),
                          suffixText: 'min',
                        ),
                        validator: (value) {
                          final minutes = int.tryParse(value!.trim());
                          return minutes == null ||
                                  minutes < 1 ||
                                  minutes > 525600
                              ? 'Enter valid minutes'
                              : null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const NoticeCard(
                  message: 'Charges are proportional to the time used. For example, S/ 5.00 per 60 min costs S/ 2.50 for 30 min.',
                ),
                if (_error case final message?) ...[
                  const SizedBox(height: 12),
                  NoticeCard(message: message),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving || _savingRule ? null : _save,
                  child: TrText(_saving ? 'Saving…' : 'Save configuration'),
                ),
              ],
            ],
          ),
        );
}

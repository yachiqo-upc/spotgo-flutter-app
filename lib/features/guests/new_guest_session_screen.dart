import 'package:spotgo_mobile_app/l10n/app_localizations.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/cards.dart';
import '../../core/widgets/page_layout.dart';
import '../../data/models/guest_session.dart';
import 'guest_payment_selector.dart';
import '../../data/models/parking_spot.dart';
import '../../data/repositories/parking_repository.dart';
import '../../domain/parking_rules.dart';

/// Registers a guest session for an external vehicle (mockup 22, US03
/// scenarios 1, 2 and 4). No Driver account or reservation is created.
class NewGuestSessionScreen extends StatefulWidget {
  const NewGuestSessionScreen({super.key, this.initialSpotId});

  final String? initialSpotId;

  @override
  State<NewGuestSessionScreen> createState() => _NewGuestSessionScreenState();
}

class _NewGuestSessionScreenState extends State<NewGuestSessionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _plate = TextEditingController();
  final _color = TextEditingController();
  VehicleType _vehicleType = VehicleType.car;
  PhysicalPaymentMethod _paymentMethod = PhysicalPaymentMethod.cash;
  String? _spotId;
  String? _floorId;
  Duration _duration = const Duration(hours: 2);
  Timer? _clockTimer;
  bool _saving = false;
  String? _error;

  static const _durations = [
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(hours: 2),
    Duration(hours: 3),
    Duration(hours: 4),
    Duration(hours: 6),
    Duration(hours: 8),
  ];

  @override
  void initState() {
    super.initState();
    _spotId = widget.initialSpotId;
    _clockTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _plate.dispose();
    _color.dispose();
    super.dispose();
  }

  Future<String?> _pick(String title, List<Widget> items) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: FractionallySizedBox(
            heightFactor: .72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TrText(
                    title,
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: items,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Future<void> _submit() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;
    final spotId = _spotId;
    final admin = AdminScope.of(context);
    final spot = spotId == null ? null : admin.spotById(spotId);
    if (spot == null ||
        !spot.canStartGuestSession ||
        admin.zoneById(spot.zoneId)?.isActive != true) {
      setState(() => _error = 'Choose an available parking spot.');
      return;
    }

    setState(() => _saving = true);
    try {
      final session = await AdminScope.of(context).startGuestSession(
        GuestSessionDraft(
          plate: _plate.text,
          vehicleType: _vehicleType,
          color: _color.text,
          spotId: spot.id,
          expectedDuration: _duration,
          paymentMethod: _paymentMethod,
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: TrText(
            'Guest session ${session.id} started for ${session.plate} '
            'at ${session.spotCode}',
          ),
        ),
      );
      Navigator.of(context).pop();
    } on ParkingRuleException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'The session could not be started. Try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    final floors = admin.zones.where((zone) => zone.isActive).toList();
    final requestedFloor =
        _floorId ??
        (widget.initialSpotId == null
            ? null
            : admin.spotById(widget.initialSpotId!)?.zoneId);
    final floorId = floors.any((zone) => zone.id == requestedFloor)
        ? requestedFloor
        : null;
    final assignable = floorId == null
        ? []
        : admin
              .spotsOfZone(floorId)
              .where((spot) => spot.canStartGuestSession)
              .toList();
    final selectedSpot = assignable
        .where((spot) => spot.id == _spotId)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(title: const TrText('New guest session')),
      body: SafeArea(
        child: SingleChildScrollView(
          child: PageContainer(
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TrText(
                    'Register external vehicle',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  TrText(
                    '${admin.facilityName} · create a manual assignment '
                    'before the vehicle enters.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    key: const Key('guest-plate'),
                    controller: _plate,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.next,
                    maxLength: 8,
                    decoration: const InputDecoration(
                      label: TrText('License plate'),
                      hint: TrText('B7N-216'),
                      counterText: '',
                    ),
                    validator: ParkingRules.validatePlate,
                  ),
                  const SizedBox(height: 14),
                  if (!admin.usesLiveData)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<VehicleType>(
                            key: const Key('guest-vehicle-type'),
                            initialValue: _vehicleType,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              label: TrText('Vehicle type'),
                            ),
                            items: [
                              for (final type in VehicleType.values)
                                DropdownMenuItem(
                                  value: type,
                                  child: TrText(type.label),
                                ),
                            ],
                            onChanged: (value) => setState(
                              () => _vehicleType = value ?? _vehicleType,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            key: const Key('guest-color'),
                            controller: _color,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              label: TrText('Color'),
                              hint: TrText('Optional'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 14),
                  _PickerField(
                    key: ValueKey(('guest-floor', floorId)),
                    label: 'Parking floor / zone',
                    value: floors
                        .where((floor) => floor.id == floorId)
                        .firstOrNull
                        ?.name,
                    hint: floors.isEmpty
                        ? 'No active floors or zones'
                        : 'Choose a floor or zone',
                    onTap: _saving || floors.isEmpty
                        ? null
                        : () async {
                            final floor = await _pick('Select parking floor', [
                              for (final floor in floors)
                                InfoRow(
                                  title: floor.name,
                                  subtitle:
                                      '${admin.spotsOfZone(floor.id).where((spot) => spot.canStartGuestSession).length} available spots',
                                  trailingWidget: Icon(
                                    floor.id == floorId
                                        ? Icons.check
                                        : Icons.chevron_right,
                                  ),
                                  onTap: () =>
                                      Navigator.of(context).pop(floor.id),
                                ),
                            ]);
                            if (!mounted || floor == null || floor == floorId) {
                              return;
                            }
                            setState(() {
                              _floorId = floor;
                              _spotId = null;
                            });
                          },
                  ),
                  const SizedBox(height: 14),
                  _PickerField(
                    key: const Key('guest-spot'),
                    label: 'Parking spot',
                    value: selectedSpot == null
                        ? null
                        : '${selectedSpot.code} · ${selectedSpot.type.label}',
                    hint: floorId == null
                        ? 'Choose a floor first'
                        : assignable.isEmpty
                        ? 'No available spots on this floor'
                        : 'Choose an available spot',
                    onTap: _saving || assignable.isEmpty
                        ? null
                        : () async {
                            final groups = <String, List<ParkingSpot>>{};
                            for (final spot in assignable) {
                              final row = RegExp(r'^([A-Za-z]+)[- ]')
                                  .firstMatch(spot.code)
                                  ?.group(1)
                                  ?.toUpperCase();
                              (groups[row ?? 'Other'] ??= []).add(spot);
                            }
                            final spotId = await _pick('Select parking spot', [
                              for (final entry in groups.entries) ...[
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    4,
                                    12,
                                    0,
                                    4,
                                  ),
                                  child: TrText(
                                    entry.key == 'Other'
                                        ? 'Other spots'
                                        : 'Row ${entry.key}',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                ),
                                SectionCard(
                                  children: [
                                    for (final spot in entry.value)
                                      InfoRow(
                                        title: spot.code,
                                        subtitle: spot.type.label,
                                        trailingWidget: Icon(
                                          spot.id == selectedSpot?.id
                                              ? Icons.check
                                              : Icons.chevron_right,
                                        ),
                                        onTap: () =>
                                            Navigator.of(context).pop(spot.id),
                                      ),
                                  ],
                                ),
                              ],
                            ]);
                            if (mounted && spotId != null) {
                              setState(() => _spotId = spotId);
                            }
                          },
                  ),
                  if (selectedSpot != null) ...[
                    const SizedBox(height: 6),
                    TrText(
                      '${admin.zoneById(selectedSpot.zoneId)?.name ?? ''} · '
                      'sensor ${selectedSpot.sensorHealth.label.toLowerCase()}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (admin.usesLiveData) ...[
                    InfoRow(
                      title: 'Entry time',
                      trailing: Formatters.time(admin.now),
                    ),
                    const InfoRow(
                      title: 'Exit time',
                      trailing: 'Recorded at checkout',
                    ),
                    const SizedBox(height: 8),
                    const TrText('Payment method at exit'),
                    const SizedBox(height: 6),
                    GuestPaymentSelector(
                      selected: _paymentMethod,
                      onSelected: (value) =>
                          setState(() => _paymentMethod = value),
                    ),
                  ] else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: InputDecorator(
                            decoration: const InputDecoration(
                              label: TrText('Start time'),
                            ),
                            child: TrText(
                              'Now · ${Formatters.time(admin.now)}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<Duration>(
                            key: const Key('guest-duration'),
                            initialValue: _duration,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              label: TrText('Expected duration'),
                            ),
                            items: [
                              for (final d in _durations)
                                DropdownMenuItem(
                                  value: d,
                                  child: TrText(Formatters.duration(d)),
                                ),
                            ],
                            onChanged: (value) =>
                                setState(() => _duration = value ?? _duration),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  NoticeCard(
                    title: 'Assignment rules',
                    message:
                        '${context.tr('Only Available spots can start a session.')} '
                        '${floorId == null ? '' : '${context.tr('${assignable.length} available on this floor.')} '}'
                        '${context.tr('Reserved, Occupied and Unavailable spots are blocked. No Driver account, reservation or digital payment is created; payment is collected at the exit.')}',
                  ),
                  const SizedBox(height: 16),
                  if (_error != null) ...[
                    Container(
                      key: const Key('guest-error'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.dangerMuted,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: TrText(
                        _error!,
                        style: const TextStyle(color: AppColors.danger),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  FilledButton(
                    key: const Key('guest-start'),
                    onPressed: _saving || selectedSpot == null ? null : _submit,
                    child: _saving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          )
                        : const TrText('Start guest session'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    super.key,
    required this.label,
    this.value,
    required this.hint,
    this.onTap,
  });
  final String label;
  final String? value;
  final String hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(12),
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(label: TrText(label), enabled: onTap != null),
      child: Row(
        children: [
          Expanded(
            child: TrText(
              value ?? hint,
              style: TextStyle(
                color: onTap == null || value == null
                    ? AppColors.textMuted
                    : AppColors.textPrimary,
              ),
            ),
          ),
          Icon(
            Icons.expand_more,
            color: onTap == null ? AppColors.textMuted : AppColors.textPrimary,
          ),
        ],
      ),
    ),
  );
}

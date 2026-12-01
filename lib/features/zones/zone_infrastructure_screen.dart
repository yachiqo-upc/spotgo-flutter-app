import 'package:spotgo_mobile_app/l10n/app_localizations.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/action_notice_sheet.dart';
import '../../core/widgets/cards.dart';
import '../../data/models/parking_zone.dart';
import '../../data/models/parking_spot.dart';
import '../../data/remote/remote_parking_repository.dart';
import '../../domain/parking_rules.dart';

typedef ZonePlanDraft = ({
  Uint8List image,
  List<FloorPlanSpot> spots,
  Map<String, Set<SpotType>> types,
});

class ZoneInfrastructureScreen extends StatefulWidget {
  const ZoneInfrastructureScreen({
    super.key,
    this.zoneId,
    this.draft,
    this.initialPlan,
    this.onPlanSelected,
  });

  final String? zoneId;
  final ParkingZone? draft;
  final ZonePlanDraft? initialPlan;
  final ValueChanged<ZonePlanDraft>? onPlanSelected;

  @override
  State<ZoneInfrastructureScreen> createState() =>
      _ZoneInfrastructureScreenState();
}

class _ZoneInfrastructureScreenState extends State<ZoneInfrastructureScreen> {
  static const _picker = MethodChannel('spotgo/floor-plan');
  late String? _zoneId = widget.zoneId;
  FloorPlanPreview? _current;
  late Uint8List? _selectedImage = widget.initialPlan?.image;
  late List<FloorPlanSpot> _detected = widget.initialPlan?.spots ?? [];
  late final _spotTypes = <String, Set<SpotType>>{
    ...?widget.initialPlan?.types,
  };
  final _savedTypes = <String, Set<SpotType>>{};
  String? _error;
  bool _busy = false;
  bool _loaded = false;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _load();
  }

  Future<void> _load() async {
    final repository = AdminScope.of(context).liveParking!;
    final zoneId = _zoneId;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final plan = zoneId == null
          ? null
          : await repository.currentFloorPlan(zoneId);
      if (!mounted) return;
      setState(() {
        _current = plan;
        _loaded = true;
      });
    } on ParkingRuleException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not load the floor plan. Check the connection and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switchFloor(String? next) async {
    if (next == null || next == _zoneId || _busy) return;
    if (_selectedImage != null) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const TrText('Switch floors?'),
          content: const TrText(
            'The selected file and unsaved spot edits will be discarded.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const TrText('Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const TrText('Switch floor'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() {
      _zoneId = next;
      _current = null;
      _loaded = false;
      _selectedImage = null;
      _detected = [];
      _spotTypes.clear();
      _savedTypes.clear();
    });
    await _load();
  }

  Future<void> _chooseFloor() async {
    final admin = AdminScope.of(context);
    final next = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .65,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              TrText(
                'Choose a floor',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              for (final zone in admin.zones)
                Card(
                  child: InfoRow(
                    title: zone.name,
                    subtitle: '${admin.spotsOfZone(zone.id).length} spots',
                    trailingWidget: Icon(
                      zone.id == _zoneId
                          ? Icons.check_circle_outline
                          : Icons.chevron_right,
                    ),
                    onTap: () => Navigator.of(sheetContext).pop(zone.id),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted) await _switchFloor(next);
  }

  Future<void> _showSaveError(String title, String message) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: TrText(title),
        content: TrText(message),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const TrText('OK'),
          ),
        ],
      ),
    );
  }

  void _showSpotTypes() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const TrText('Parking spot types'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final type in SpotType.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: TrText(_typeName(type)),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const TrText('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseImage() async {
    final repository = AdminScope.of(context).liveParking!;
    String? invalidFile;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final hasConsent =
          await _picker.invokeMethod<bool>('hasConsent') ?? false;
      if (!mounted) return;
      if (!hasConsent) {
        final allowed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            icon: const Icon(Icons.image_outlined),
            title: const TrText('Allow SpotGo to open a floor plan?'),
            content: const TrText(
              'SpotGo can read only the photo or file you choose for this floor plan.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const TrText('Not now'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(100, 44)),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const TrText('Allow'),
              ),
            ],
          ),
        );
        if (allowed != true || !mounted) return;
        await _picker.invokeMethod<void>('saveConsent');
        if (!mounted) return;
      }
      final image = await _picker.invokeMethod<Uint8List>('chooseImage', {
        'source': 'files',
      });
      if (image == null || !mounted) return;
      setState(() {
        _selectedImage = null;
        _detected = [];
        _spotTypes.clear();
      });
      if (!_isFloorPlanImage(image)) {
        invalidFile =
            'The selected file is not a PNG or JPG image, or it exceeds 10 MB.';
        return;
      }
      final spots = await repository.analyzeFloorPlan(image);
      if (!mounted) return;
      setState(() {
        _selectedImage = image;
        _detected = spots;
        if (spots.isEmpty) {
          _error =
              'No parking spots were detected. Choose a clearer floor plan.';
        }
      });
    } on MissingPluginException {
      if (mounted) {
        setState(
          () => _error = 'The Android file picker is unavailable. Stop the app and run it again from Android Studio.',
        );
      }
    } on PlatformException catch (error) {
      if (error.code == 'READ_FAILED') {
        invalidFile = error.message ?? 'The selected file could not be opened.';
      } else if (mounted) {
        setState(
          () => _error = error.message ?? 'Could not open the selected image.',
        );
      }
    } on ParkingRuleException catch (error) {
      if (error.message.contains('PNG') || error.message.contains('JPEG')) {
        invalidFile = error.message;
      } else if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not analyze the selected image.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      if (mounted && invalidFile != null) {
        final retry = await showActionNoticeSheet(
          context,
          title: 'Choose a valid PNG or JPG',
          message: '$invalidFile\nAccepted formats: PNG/JPG · Maximum 10 MB.',
          status: 'Invalid floor plan file',
          statusColor: AppColors.danger,
          action: 'Choose another file',
        );
        if (mounted && retry == true) await _chooseImage();
      }
    }
  }

  bool _isFloorPlanImage(Uint8List image) {
    if (image.length < 8 || image.length > 10 * 1024 * 1024) return false;
    const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
    final png = pngSignature.indexed.every(
      (entry) => image[entry.$1] == entry.$2,
    );
    final jpeg = image[0] == 255 && image[1] == 216 && image[2] == 255;
    return png || jpeg;
  }

  Future<void> _publish() async {
    final image = _selectedImage;
    if (image == null || _detected.isEmpty || _busy) return;
    if (widget.onPlanSelected case final select?) {
      select((
        image: image,
        spots: List.of(_detected),
        types: Map.of(_spotTypes),
      ));
      Navigator.of(context).pop();
      return;
    }
    final admin = AdminScope.of(context);
    final repository = admin.liveParking!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final published = await repository.publishFloorPlan(
        image: image,
        expectedVersion: _current?.version ?? 0,
        spotTypes: _spotTypes,
        zoneId: _zoneId,
        draft: widget.draft,
      );
      await admin.refreshAfterChange();
      if (!mounted) return;
      final message =
          published.billingStatus == null ||
              published.billingStatus == 'APPROVED'
          ? 'Floor plan published'
          : 'Floor plan published. Open Billing → Additional spots to pay and activate the new spots.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: TrText(message)));
      Navigator.of(context).pop(published.zoneId);
    } on ParkingRuleException catch (error) {
      await _showSaveError('Could not publish floor plan', error.message);
    } catch (_) {
      await _showSaveError(
        'Publication could not be confirmed',
        'Reopen the floor to check whether the plan was saved before trying again.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editTypes(
    List<FloorPlanSpot> spots,
    Map<String, Set<SpotType>> types,
  ) async {
    final admin = AdminScope.of(context);
    final draft = _selectedImage != null;
    final selected = <String>{};
    final pending = <String, Set<SpotType>>{};
    final groupLabels = <SpotType>{};
    final groupBaseline = <String, Set<SpotType>>{};
    Set<SpotType> labelsFor(String code) =>
        {...?(pending[code] ?? types[code])}..remove(SpotType.standard);
    void savePending(String code, Set<SpotType> labels) {
      final original = {...?types[code]}..remove(SpotType.standard);
      if (setEquals(labels, original)) {
        pending.remove(code);
      } else {
        pending[code] = labels;
      }
    }

    final result = await showModalBottomSheet<Map<String, Set<SpotType>>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          key: const Key('spot-label-editor'),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                TrText(
                  'Edit spots',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                TrText(
                  selected.isEmpty
                      ? 'Select one or more spots to edit their labels.'
                      : '${selected.length} spots selected',
                ),
                const SizedBox(height: 12),
                _PlanImage(
                  image: null,
                  spots: spots,
                  types: {...types, ...pending},
                  selected: selected,
                  onSelect: (code) => update(() {
                    if (!selected.remove(code)) selected.add(code);
                    groupLabels.clear();
                    groupBaseline
                      ..clear()
                      ..addEntries(
                        selected.map((code) => MapEntry(code, labelsFor(code))),
                      );
                  }),
                ),
                const SizedBox(height: 16),
                TrText(
                  'Spot labels',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                TrText(
                  selected.length > 1
                      ? 'Labels are added to each selected spot. Choose Standard to clear them all.'
                      : 'Select Standard to clear the other labels.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in SpotType.values)
                      FilterChip(
                        label: TrText(_typeName(option)),
                        showCheckmark: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        selected: selected.length > 1
                            ? groupLabels.contains(option)
                            : selected.isNotEmpty &&
                                  (option == SpotType.standard
                                      ? labelsFor(selected.single).isEmpty
                                      : labelsFor(selected.single)
                                            .contains(option)),
                        onSelected: selected.isEmpty
                            ? null
                            : (enabled) => update(() {
                                if (selected.length > 1) {
                                  if (!enabled) {
                                    groupLabels.remove(option);
                                  } else {
                                    if (option == SpotType.standard) {
                                      groupLabels.clear();
                                    } else {
                                      groupLabels.remove(SpotType.standard);
                                    }
                                    groupLabels.add(option);
                                  }
                                  for (final code in selected) {
                                    savePending(
                                      code,
                                      groupLabels.contains(SpotType.standard)
                                          ? <SpotType>{}
                                          : {
                                              ...groupBaseline[code]!,
                                              ...groupLabels,
                                            },
                                    );
                                  }
                                } else {
                                  final code = selected.single;
                                  final labels = labelsFor(code);
                                  if (option == SpotType.standard) {
                                    labels.clear();
                                  } else if (enabled) {
                                    labels.add(option);
                                  } else {
                                    labels.remove(option);
                                  }
                                  savePending(code, labels);
                                }
                              }),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        child: const TrText('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: pending.isEmpty
                            ? null
                            : () => Navigator.pop(context, pending),
                        child: TrText(draft ? 'Apply labels' : 'Save changes'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || result == null) return;
    if (draft) {
      setState(() => _spotTypes.addAll(result));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await admin.liveParking!.updatePublishedSpotTypes(
        _zoneId!,
        _current!.version,
        result,
      );
      if (!mounted) return;
      setState(() => _savedTypes.addAll(result));
      unawaited(admin.refreshAfterChange());
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: TrText('Spot types saved')));
    } on ParkingRuleException catch (error) {
      await _showSaveError('Could not save spot labels', error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not save the spot types. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _typeName(SpotType type) => switch (type) {
    SpotType.standard => 'Standard (STD)',
    SpotType.covered => 'Covered (COV)',
    SpotType.ev => 'Electric charging (EV)',
    SpotType.accessible => 'Accessible (ACC)',
  };
  @override
  Widget build(BuildContext context) {
    final admin = AdminScope.of(context);
    final zoneName =
        widget.draft?.name ?? admin.zoneById(_zoneId ?? '')?.name ?? '';
    final current = _current;
    final selected = _selectedImage;
    final theme = Theme.of(context);
    final storedTypes = <String, Set<SpotType>>{
      if (_zoneId case final zoneId?)
        for (final spot in admin.spotsOfZone(zoneId)) spot.code: spot.labels,
    };
    final shownSpots = selected == null
        ? current?.spots ?? const <FloorPlanSpot>[]
        : _detected;
    final shownTypes = {
      ...storedTypes,
      ..._savedTypes,
      if (selected != null) ..._spotTypes,
    };
    return Scaffold(
      appBar: AppBar(
        title: const TrText('Upload floor plan'),
        actions: [
          IconButton(
            tooltip: context.tr('Parking spot types'),
            icon: const Icon(Icons.info_outline),
            onPressed: _showSpotTypes,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TrText(
              'Add or replace a floor plan',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            const TrText('Choose a PNG or JPEG to update the parking map.'),
            const SizedBox(height: 16),
            InputDecorator(
              decoration: const InputDecoration(
                label: TrText('Parking facility'),
              ),
              child: TrText(admin.facilityName),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _zoneId == null || _busy ? null : _chooseFloor,
              child: InputDecorator(
                decoration: const InputDecoration(
                  label: TrText('Floor / level'),
                ),
                child: Row(
                  children: [
                    Expanded(child: TrText(zoneName)),
                    if (_zoneId != null)
                      const Icon(Icons.expand_more, size: 20),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) ...[
              const SizedBox(height: 8),
              NoticeCard(icon: Icons.error_outline, message: _error!),
            ],
            if (_loaded) ...[
              const SizedBox(height: 12),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                  child: Column(
                    children: [
                      TrText(
                        'Floor plan file',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      TrText(
                        'PNG or JPG · Maximum 10 MB',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton(
                        onPressed: _busy ? null : _chooseImage,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(160, 48),
                        ),
                        child: const TrText('Choose file'),
                      ),
                    ],
                  ),
                ),
              ),
              if (selected != null || current != null) ...[
                const SizedBox(height: 16),
                TrText(
                  selected == null
                      ? 'Current floor plan'
                      : 'Replacement preview',
                  style: theme.textTheme.titleMedium,
                ),
                if (shownSpots.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _PlanImage(
                    image: selected ?? current?.image,
                    spots: shownSpots,
                    types: shownTypes,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _editTypes(shownSpots, shownTypes),
                    child: const TrText('Edit spots'),
                  ),
                ] else
                  const TrText('No mapped parking spots.'),
              ],
              const SizedBox(height: 16),
              const NoticeCard(
                title: 'Before uploading',
                message: 'Use a clear top-down floor plan. Invalid file types, oversized images or unreadable files will be rejected before upload.',
              ),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _busy || _selectedImage == null || _detected.isEmpty
                    ? null
                    : _publish,
                child: TrText(
                  _busy
                      ? 'Working…'
                      : widget.onPlanSelected != null
                      ? 'Use this floor plan'
                      : _current == null
                      ? 'Upload floor plan'
                      : 'Replace floor plan',
                ),
              ),
            ] else if (!_busy)
              OutlinedButton(onPressed: _load, child: const TrText('Retry')),
          ],
        ),
      ),
    );
  }
}

class _PlanImage extends StatelessWidget {
  const _PlanImage({
    required this.image,
    required this.spots,
    required this.types,
    this.selected = const {},
    this.onSelect,
  });

  final Uint8List? image;
  final List<FloorPlanSpot> spots;
  final Map<String, Set<SpotType>> types;
  final Set<String> selected;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: InteractiveViewer(
      maxScale: 5,
      child: ColoredBox(
        color: const Color(0xFF171B27),
        child: Stack(
          children: [
            if (image case final bytes?)
              ExcludeSemantics(
                child: Opacity(
                  opacity: 0,
                  child: Image.memory(
                    bytes,
                    width: double.infinity,
                    fit: BoxFit.fitWidth,
                  ),
                ),
              )
            else
              const AspectRatio(aspectRatio: 1.5, child: SizedBox.expand()),
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, bounds) => Stack(
                  children: [
                    for (final spot in spots)
                      Positioned(
                        left: spot.x * bounds.maxWidth,
                        top: spot.y * bounds.maxHeight,
                        width: spot.width * bounds.maxWidth,
                        height: spot.height * bounds.maxHeight,
                        child: _SpotTypeTile(
                          code: spot.code,
                          types: types[spot.code] ?? const {},
                          selected: selected.contains(spot.code),
                          onTap: onSelect == null
                              ? null
                              : () => onSelect!(spot.code),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SpotTypeTile extends StatelessWidget {
  const _SpotTypeTile({
    required this.code,
    required this.types,
    required this.selected,
    this.onTap,
  });

  final String code;
  final Set<SpotType> types;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(5));
    return Semantics(
      label: 'Spot $code, ${types.map((type) => type.label).join(", ")}',
      button: onTap != null,
      selected: selected,
      child: Material(
        color: selected ? const Color(0xFFE2E2E2) : const Color(0xFF292931),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? Colors.black : Colors.white54,
            width: 1,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: DefaultTextStyle(
                style: TextStyle(
                  color: selected ? Colors.black : Colors.white,
                  fontWeight: FontWeight.w600,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TrText(code, style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

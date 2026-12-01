import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'es.dart';

class AppLocalizations {
  AppLocalizations(this._messages);

  static const delegate = _AppLocalizationsDelegate();
  final Map<String, String> _messages;
  static final _english = AppLocalizations(const {});
  static final _spanish = AppLocalizations(spanishMessages);

  String translate(String text) {
    if (_messages.isEmpty) return text;
    final direct = _messages[text];
    if (direct != null) return direct;
    final spot = _spotMessage.firstMatch(text);
    if (spot != null) {
      final reason = _messages[spot[2]];
      if (reason != null) return 'Plaza ${spot[1]} $reason';
    }
    for (final (pattern, replacement) in _templates) {
      final match = pattern.firstMatch(text);
      if (match != null) {
        return replacement.replaceAllMapped(
          RegExp(r'\{(\d+)\}'),
          (group) => match[int.parse(group[1]!)] ?? '',
        );
      }
    }
    return text;
  }

  static final _spotMessage = RegExp(r'^Spot (\S+) (.+)$');

  static final _templates = <(RegExp, String)>[
    (RegExp(r'^Spot (\S+)$'), 'Plaza {1}'),
    (RegExp(r'^Rule (\d+)$'), 'Regla {1}'),
    (RegExp(r'^Floor (\d+) of (\d+)$'), 'Piso {1} de {2}'),
    (RegExp(r'^Problem (\d+) of (\d+)$'), 'Incidencia {1} de {2}'),
    (RegExp(r'^(\d+) spots$'), '{1} plazas'),
    (RegExp(r'^1 spots selected$'), '1 plaza seleccionada'),
    (RegExp(r'^(\d+) spots selected$'), '{1} plazas seleccionadas'),
    (
      RegExp(
        r"^Your Administrator account is assigned to (.+)\. Reservations follow each zone's operating hours and changes are recorded in audit history\.$",
      ),
      'Tu cuenta de administrador está asignada a {1}. Las reservas siguen el horario de cada zona y los cambios quedan en el historial de auditoría.',
    ),
    (RegExp(r'^(\d+) available spots$'), '{1} plazas disponibles'),
    (RegExp(r'^(\d+) occupied$'), '{1} ocupadas'),
    (
      RegExp(r'^(\d+) available on this floor\.$'),
      '{1} disponibles en este piso.',
    ),
    (RegExp(r'^Spot (\S+) · (.+)$'), 'Plaza {1} · {2}'),
    (
      RegExp(r'^Release spot (\S+) from the schedule for (.+)\.$'),
      '¿Quitar la plaza {1} del horario de {2}?',
    ),
    (RegExp(r'^From (.+)$'), 'Desde {1}'),
    (RegExp(r'^Until (.+)$'), 'Hasta {1}'),
    (RegExp(r'^Now · (.+)$'), 'Ahora · {1}'),
    (RegExp(r'^Today · (.+)$'), 'Hoy · {1}'),
    (RegExp(r'^(\d+ (?:min|h|d)) ago$'), 'Hace {1}'),
    (RegExp(r'^(.+) / month$'), '{1} / mes'),
    (RegExp(r'^Session (.+) closed$'), 'Sesión {1} cerrada'),
    (RegExp(r'^(.+) saved$'), 'Se guardó {1}'),
    (RegExp(r'^(.+) · real-time spot status$'), '{1} · estado en tiempo real'),
    (RegExp(r'^(.+) · All zones$'), '{1} · Todas las zonas'),
    (
      RegExp(r'^(.+) · (\d+) spots · (\d+) free$'),
      '{1} · {2} plazas · {3} libres',
    ),
    (
      RegExp(r'^(.+) · (\d+) spots · (\d+) available zones$'),
      '{1} · {2} plazas · {3} zonas disponibles',
    ),
    (
      RegExp(r'^(.+) · (.+) · Live status$'),
      '{1} · {2} · Estado en tiempo real',
    ),
    (RegExp(r'^Peak (\d+% · .+)$'), 'Pico {1}'),
    (RegExp(r'^(.+) avg occupancy$'), 'Ocupación media de {1}'),
    (RegExp(r'^(\d+) / (\d+) online$'), '{1} / {2} en línea'),
    (RegExp(r'^Pay (.+) for (.+) with (.+)\?$'), '¿Pagar {1} por {2} con {3}?'),
    (
      RegExp(r'^Retry the payment of (.+) with (.+)\?$'),
      '¿Reintentar el pago de {1} con {2}?',
    ),
    (RegExp(r'^Delete (.+)\?$'), '¿Eliminar {1}?'),
  ];
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'es';

  @override
  Future<AppLocalizations> load(Locale locale) {
    if (locale.languageCode == 'en') {
      return SynchronousFuture(AppLocalizations._english);
    }
    return SynchronousFuture(AppLocalizations._spanish);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

extension AppTranslation on BuildContext {
  String tr(String value) =>
      Localizations.of<AppLocalizations>(
        this,
        AppLocalizations,
      )?.translate(value) ??
      value;
}

/// Localizes interface copy while retaining the original Text layout options.
class TrText extends Text {
  const TrText(
    super.data, {
    super.key,
    super.style,
    super.textAlign,
    super.maxLines,
    super.overflow,
    super.softWrap,
    super.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) => Text(
    context.tr(data!),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
    softWrap: softWrap,
    semanticsLabel: semanticsLabel == null ? null : context.tr(semanticsLabel!),
  ).build(context);
}

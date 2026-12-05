// Ruta: mobile_app/lib/core/utils/formatters.dart
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

const _weekdays = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
const _months = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre',
  'octubre', 'noviembre', 'diciembre'];

String longDate(DateTime d) => '${_weekdays[d.weekday - 1]}, ${d.day} de ${_months[d.month - 1]}';

String grams(num value) => '${value.toStringAsFixed(value % 1 == 0 ? 0 : 1)} g';

String kcal(num value) => '${value.round()} kcal';

double asDouble(Object? v) => v == null ? 0 : (v as num).toDouble();

double? asDoubleOrNull(Object? v) => v == null ? null : (v as num).toDouble();

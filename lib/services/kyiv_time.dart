import 'package:timezone/data/latest.dart' as database;
import 'package:timezone/timezone.dart' as tz;

final kyiv = _loadKyiv();

tz.Location _loadKyiv() {
  database.initializeTimeZones();
  return tz.getLocation('Europe/Kyiv');
}

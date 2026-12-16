import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'prefs.dart';

final darkProvider = StateProvider<bool>((ref) => Prefs.dark);

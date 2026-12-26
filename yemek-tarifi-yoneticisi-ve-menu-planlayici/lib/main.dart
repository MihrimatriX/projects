import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('tr_TR');
  // Riverpod 3 hata veren sağlayıcıları ~40 sn boyunca yeniden dener ve bu sürede hata
  // yerine yükleniyor gösterir; hata hemen görünsün, tekrar denemeyi kullanıcı başlatsın.
  runApp(ProviderScope(retry: (_, _) => null, child: const MyApp()));
}

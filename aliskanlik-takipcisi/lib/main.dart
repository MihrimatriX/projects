import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/home_widget_service.dart';
import 'core/notification_service.dart';

Future<void> main() async {
  await bootstrap();
  await NotificationService.init();
  await HomeWidgetService.init();
  // Riverpod 3 hata veren sağlayıcıları ~40 sn boyunca yeniden dener ve bu sürede hata
  // yerine yükleniyor gösterir; hata hemen görünsün, tekrar denemeyi kullanıcı başlatsın.
  runApp(ProviderScope(retry: (_, _) => null, child: const MyApp()));
}

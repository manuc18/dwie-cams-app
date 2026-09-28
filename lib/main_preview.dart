import 'package:flutter/material.dart';

import 'app/app_bootstrap.dart';
import 'main.dart' as participant_app;
import 'ui/participant/task_preview_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    AppBootstrap(
      loader: participant_app.buildAppRuntime,
      taskPreviewBuilder: (controller) =>
          TaskPreviewScreen(controller: controller),
    ),
  );
}

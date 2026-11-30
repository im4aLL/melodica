import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/melodica_app.dart';

/// Application entry point for Melodica.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const MelodicaApp());
}

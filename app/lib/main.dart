import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'client.dart';
import 'core.dart';
import 'lab.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Api.prefs = await SharedPreferences.getInstance();
  final desktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  runApp(FotoLabApp(home: desktop ? const LabGate() : const HomePage()));
}

class FotoLabApp extends StatelessWidget {
  const FotoLabApp({super.key, required this.home});
  final Widget home;

  @override
  Widget build(BuildContext context) =>
      MaterialApp(title: 'FotoLab KS', debugShowCheckedModeBanner: false, theme: theme(), home: home);
}

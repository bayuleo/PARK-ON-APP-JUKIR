import 'package:flutter/material.dart';

import '../features/enrollment/enrollment_screen.dart';
import '../features/home/home_screen.dart';
import '../features/login/login_screen.dart';
import 'app_controller.dart';

class ParkOnApp extends StatelessWidget {
  const ParkOnApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Park-On Jukir',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B6E4F)),
        useMaterial3: true,
        // Petugas memakai HP di luar ruangan: tombol dan teks dibuat besar.
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(88, 56),
            textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      home: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => switch (controller.stage) {
          AppStage.starting => const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            ),
          AppStage.enrollment => EnrollmentScreen(controller: controller),
          AppStage.login => LoginScreen(controller: controller),
          AppStage.home => HomeScreen(
              key: ValueKey(controller.services.auth.employeeId),
              controller: controller,
            ),
        },
      ),
    );
  }
}

/// Banner pesan sederhana di atas formulir.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({super.key, required this.text, this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: isError ? scheme.errorContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: isError ? scheme.onErrorContainer : scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

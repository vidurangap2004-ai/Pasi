import 'package:flutter/material.dart';

ThemeData appTheme(Brightness brightness) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF3F51B5),
        brightness: brightness,
      ),
      inputDecorationTheme:
          const InputDecorationTheme(border: OutlineInputBorder()),
    );

import 'package:flutter/material.dart';
import 'pages/login_page.dart';
import 'pages/main_navigation_page.dart';

class CampusFallDetectionApp extends StatefulWidget {
  const CampusFallDetectionApp({super.key});

  @override
  State<CampusFallDetectionApp> createState() =>
      _CampusFallDetectionAppState();
}

class _CampusFallDetectionAppState extends State<CampusFallDetectionApp> {
  bool _isLoggedIn = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '校園跌倒警報系統',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: _isLoggedIn
          ? MainNavigationPage(
              onLogout: () {
                setState(() {
                  _isLoggedIn = false;
                });
              },
            )
          : LoginPage(
              onLoginSuccess: () {
                setState(() {
                  _isLoggedIn = true;
                });
              },
            ),
    );
  }
}

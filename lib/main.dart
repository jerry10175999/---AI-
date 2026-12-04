import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'pages/home_page.dart';
import 'pages/settings_page.dart';

import 'firebase_options.dart';
import 'services/fcm_service.dart';
import 'pages/alert_page.dart';
import 'widgets/fall_alert_listener.dart';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:webview_flutter/webview_flutter.dart';
import 'services/local_notification_service.dart';



@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(
    RemoteMessage message,
    ) async {
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  print('==============================================');
  print('[FCM Background] 收到背景訊息');
  print('[FCM Background] messageId = ${message.messageId}');
  print('[FCM Background] title = ${message.notification?.title}');
  print('[FCM Background] body = ${message.notification?.body}');
  print('[FCM Background] data = ${message.data}');
  print('==============================================');
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  FirebaseMessaging.onBackgroundMessage(
    firebaseMessagingBackgroundHandler,
  );

  await FcmService.instance.initialize();

  await LocalNotificationService.instance.initialize();

  runApp(const CampusFallDetectionApp());
}

class CampusFallDetectionApp extends StatelessWidget {
  const CampusFallDetectionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '校園跌倒警報系統',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: FallAlertListener(
        child: MainNavigationPage(
          onLogout: () {},
        ),
      ),
    );
  }
}

class AppEntryPage extends StatefulWidget {
  const AppEntryPage({super.key});

  @override
  State<AppEntryPage> createState() => _AppEntryPageState();
}

class _AppEntryPageState extends State<AppEntryPage> {
  bool isLoggedIn = false;

  @override
  Widget build(BuildContext context) {
    if (isLoggedIn) {
      return FallAlertListener(
        child: MainNavigationPage(
          onLogout: () => setState(() => isLoggedIn = false),
        ),
      );
    }

    return LoginPage(
      onLoginSuccess: () => setState(() => isLoggedIn = true),
    );
  }
}

class LoginPage extends StatefulWidget {
  final VoidCallback onLoginSuccess;

  const LoginPage({
    super.key,
    required this.onLoginSuccess,
  });

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final formKey = GlobalKey<FormState>();
  final accountController = TextEditingController();
  final passwordController = TextEditingController();

  bool obscurePassword = true;
  bool isLoading = false;

  @override
  void dispose() {
    accountController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (!(formKey.currentState?.validate() ?? false)) return;

    setState(() => isLoading = true);
    await Future<void>.delayed(const Duration(milliseconds: 700));

    if (!mounted) return;

    final account = accountController.text.trim();
    final password = passwordController.text;

    if (account == 'admin' && password == '123456') {
      widget.onLoginSuccess();
      return;
    }

    setState(() => isLoading = false);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('帳號或密碼錯誤'),
        backgroundColor: Colors.red,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: formKey,
                child: Column(
                  children: [
                    Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.health_and_safety,
                        size: 58,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      '校園跌倒警報系統',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text('請登入以查看即時監控與警報資訊'),
                    const SizedBox(height: 30),
                    TextFormField(
                      controller: accountController,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: '帳號',
                        prefixIcon: Icon(Icons.person),
                        border: OutlineInputBorder(),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return '請輸入帳號';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: passwordController,
                      obscureText: obscurePassword,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => login(),
                      decoration: InputDecoration(
                        labelText: '密碼',
                        prefixIcon: const Icon(Icons.lock),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          onPressed: () {
                            setState(() {
                              obscurePassword = !obscurePassword;
                            });
                          },
                          icon: Icon(
                            obscurePassword
                                ? Icons.visibility
                                : Icons.visibility_off,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return '請輸入密碼';
                        }
                        if (value.length < 6) {
                          return '密碼至少需要 6 個字元';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton.icon(
                        onPressed: isLoading ? null : login,
                        icon: isLoading
                            ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                            : const Icon(Icons.login),
                        label: Text(isLoading ? '登入中...' : '登入'),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('測試帳號：admin\n測試密碼：123456'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MainNavigationPage extends StatefulWidget {
  final VoidCallback onLogout;

  const MainNavigationPage({
    super.key,
    required this.onLogout,
  });

  @override
  State<MainNavigationPage> createState() => _MainNavigationPageState();
}

class _MainNavigationPageState extends State<MainNavigationPage> {
  int currentIndex = 0;

  final pages = const <Widget>[
    HomePage(),
    LiveMonitorPage(),
    AlertPage(),
    SettingsPage(),
  ];

  final titles = const <String>[
    '校園跌倒警報系統',
    '即時監控',
    '警報紀錄',
    '系統設定',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(titles[currentIndex]),
        centerTitle: true,
        actions: const [],
      ),
      body: IndexedStack(
        index: currentIndex,
        children: pages,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (index) {
          setState(() => currentIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: '首頁',
          ),
          NavigationDestination(
            icon: Icon(Icons.videocam_outlined),
            selectedIcon: Icon(Icons.videocam),
            label: '監控',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: '紀錄',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '設定',
          ),
        ],
      ),
    );
  }
}

class LiveMonitorPage extends StatefulWidget {
  const LiveMonitorPage({super.key});

  @override
  State<LiveMonitorPage> createState() => _LiveMonitorPageState();
}

class _LiveMonitorPageState extends State<LiveMonitorPage> {
  static const String baseUrl =
      'https://width-pretense-outdated.ngrok-free.dev';

  static const Map<String, String> _ngrokHeaders = <String, String>{
    'ngrok-skip-browser-warning': 'true',
  };

  late final WebViewController _webViewController;

  Timer? _statusTimer;

  bool _backendOnline = false;
  bool _monitoring = false;
  bool _busy = false;
  bool _videoLoaded = false;

  @override
  void initState() {
    super.initState();

    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent('CampusFallDetectionApp/1.0');

    _checkStatus();

    _statusTimer = Timer.periodic(
      const Duration(seconds: 3),
          (_) => _checkStatus(),
    );
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkStatus() async {
    try {
      final response = await http
          .get(
        Uri.parse('$baseUrl/monitor/status'),
        headers: _ngrokHeaders,
      )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final dynamic decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid monitor status response');
      }

      final bool newMonitoring = decoded['monitoring'] == true;

      if (!mounted) return;

      final bool shouldLoadVideo = newMonitoring && !_videoLoaded;

      setState(() {
        _backendOnline = true;
        _monitoring = newMonitoring;

        if (!newMonitoring) {
          _videoLoaded = false;
        }
      });

      if (shouldLoadVideo) {
        await _loadVideo();
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _backendOnline = false;
        _monitoring = false;
        _videoLoaded = false;
      });
    }
  }

  Future<void> _loadVideo() async {
    final String videoUrl =
        '$baseUrl/video_feed?t=${DateTime.now().millisecondsSinceEpoch}';

    try {
      await _webViewController.loadHtmlString(
        '''
        <!doctype html>
        <html>
          <head>
            <meta
              name="viewport"
              content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no"
            >
            <style>
              html, body {
                margin: 0;
                padding: 0;
                width: 100%;
                height: 100%;
                overflow: hidden;
                background: #000;
              }

              .video-wrap {
                width: 100vw;
                height: 100vh;
                display: flex;
                align-items: center;
                justify-content: center;
                background: #000;
              }

              img {
                width: 100%;
                height: 100%;
                object-fit: contain;
                display: block;
              }
            </style>
          </head>
          <body>
            <div class="video-wrap">
              <img src="$videoUrl" alt="YOLO 即時監控">
            </div>
          </body>
        </html>
        ''',
      );

      if (!mounted) return;

      setState(() {
        _videoLoaded = true;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _videoLoaded = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('即時影像載入失敗：$error'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _startMonitoring() async {
    if (_busy) return;

    setState(() {
      _busy = true;
    });

    try {
      final response = await http
          .post(
        Uri.parse('$baseUrl/monitor/start'),
        headers: _ngrokHeaders,
      )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      if (!mounted) return;

      setState(() {
        _backendOnline = true;
        _monitoring = true;
        _videoLoaded = false;
      });

      await Future<void>.delayed(const Duration(milliseconds: 800));

      if (!mounted) return;

      await _loadVideo();
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('無法啟動監控：$error'),
          backgroundColor: Colors.red,
        ),
      );

      await _checkStatus();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _stopMonitoring() async {
    if (_busy) return;

    setState(() {
      _busy = true;
    });

    try {
      final response = await http
          .post(
        Uri.parse('$baseUrl/monitor/stop'),
        headers: _ngrokHeaders,
      )
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        throw Exception('HTTP ${response.statusCode}');
      }

      await _webViewController.loadHtmlString(
        '''
        <!doctype html>
        <html>
          <head>
            <meta name="viewport"
                  content="width=device-width, initial-scale=1.0">
          </head>
          <body style="margin:0;background:black;"></body>
        </html>
        ''',
      );

      if (!mounted) return;

      setState(() {
        _backendOnline = true;
        _monitoring = false;
        _videoLoaded = false;
      });
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('無法關閉監控：$error'),
          backgroundColor: Colors.red,
        ),
      );

      await _checkStatus();
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    late final Color statusColor;
    late final String cameraStatus;
    late final String monitorMessage;

    if (!_backendOnline) {
      statusColor = Colors.red;
      cameraStatus = '後端離線';
      monitorMessage = '目前無法連接 YOLO 後端';
    } else if (_monitoring) {
      statusColor = Colors.green;
      cameraStatus = '監控中';
      monitorMessage = 'YOLO 即時監控中';
    } else {
      statusColor = Colors.orange;
      cameraStatus = '已關閉';
      monitorMessage = '即時監控目前已關閉';
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              color: Colors.black,
              child: _backendOnline && _monitoring
                  ? Stack(
                fit: StackFit.expand,
                children: [
                  WebViewWidget(
                    controller: _webViewController,
                  ),
                  if (!_videoLoaded)
                    const ColoredBox(
                      color: Colors.black,
                      child: Center(
                        child: CircularProgressIndicator(),
                      ),
                    ),
                ],
              )
                  : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_off,
                      size: 64,
                      color: Colors.white70,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      monitorMessage,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Card(
          child: ListTile(
            leading: Icon(
              Icons.circle,
              color: statusColor,
              size: 16,
            ),
            title: const Text('攝影機 1'),
            subtitle: const Text('YOLO 即時跌倒監控'),
            trailing: Text(cameraStatus),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.psychology),
            title: const Text('AI 辨識狀態'),
            subtitle: Text(
              !_backendOnline
                  ? '無法連接 YOLO 後端'
                  : _monitoring
                  ? '正在進行跌倒辨識'
                  : '等待啟動監控',
            ),
            trailing: Icon(
              _monitoring ? Icons.check_circle : Icons.pending,
              color: _monitoring ? Colors.green : Colors.orange,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed:
                _busy || _monitoring ? null : _startMonitoring,
                icon: _busy && !_monitoring
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                )
                    : const Icon(Icons.videocam),
                label: const Text('啟動監控'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                ),
                onPressed:
                _busy || !_monitoring ? null : _stopMonitoring,
                icon: _busy && _monitoring
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                  ),
                )
                    : const Icon(Icons.stop),
                label: const Text('關閉監控'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextButton.icon(
          onPressed: _busy ? null : _checkStatus,
          icon: const Icon(Icons.refresh),
          label: const Text('重新檢查連線'),
        ),
      ],
    );
  }
}

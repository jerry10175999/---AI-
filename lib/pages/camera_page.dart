import 'package:flutter/material.dart';
import '../services/raspberry_service.dart';

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> {
  bool _checking = false;
  bool? _connected;
  String _message = '尚未測試樹莓派連線';

  Future<void> _checkConnection() async {
    setState(() {
      _checking = true;
      _message = '正在測試連線...';
    });

    final connected = await RaspberryService.instance.checkHealth();

    if (!mounted) return;

    setState(() {
      _checking = false;
      _connected = connected;
      _message = connected ? '樹莓派連線成功' : '無法連接樹莓派';
    });
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = _connected == true
        ? Colors.green
        : _connected == false
            ? Colors.red
            : Colors.orange;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.videocam_off,
                    size: 64,
                    color: Colors.white70,
                  ),
                  SizedBox(height: 12),
                  Text(
                    '即時串流尚未設定',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: Icon(
              Icons.circle,
              color: statusColor,
              size: 16,
            ),
            title: const Text('樹莓派連線狀態'),
            subtitle: Text(_message),
            trailing: _checking
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    onPressed: _checkConnection,
                    icon: const Icon(Icons.refresh),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              '請到 lib/services/raspberry_service.dart，'
              '把 baseUrl 改成樹莓派或 Cloudflare Tunnel 網址。',
            ),
          ),
        ),
      ],
    );
  }
}

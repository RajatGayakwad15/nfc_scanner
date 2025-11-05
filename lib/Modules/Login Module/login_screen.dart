import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({Key? key}) : super(key: key);

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  String? _emailError;
  String? _passwordError;
  static const MethodChannel _usbChannel = MethodChannel('com.example.nfc/usb');
  String _lastNfcData = '';
  bool _isScanning = false;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _setupUsbListener();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _setupUsbListener() {
    _usbChannel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'nfcData':
          final String nfcData = call.arguments as String;
          setState(() {
            _lastNfcData = nfcData;
          });

          // Format the UID for display (it comes as colon-separated hex)
          final String formattedUID = nfcData.replaceAll(':', ' ');
          final now = DateTime.now();
          final timeStr =
              "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}";

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.nfc,
                              color: Colors.green, size: 20),
                        ),
                        const SizedBox(width: 8),
                        const Text('Card Read Successfully!',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Card UID',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w500)),
                          Text(formattedUID,
                              style: const TextStyle(
                                  fontSize: 16,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('Scanned at $timeStr',
                        style: const TextStyle(
                            fontSize: 12, color: Colors.white70)),
                  ],
                ),
              ),
              duration: const Duration(seconds: 4),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.green.shade800,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              margin: const EdgeInsets.all(12),
            ),
          );
          break;
        case 'permissionGranted':
          final Map<String, dynamic> device =
              call.arguments as Map<String, dynamic>;
          setState(() => _isScanning = true);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('🔓 USB Permission Granted',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text(
                      'Reader ID: ${device["vendorId"]}:${device["productId"]}',
                      style: const TextStyle(fontSize: 14)),
                  const Text('Ready to scan NFC cards...',
                      style: TextStyle(fontSize: 12, color: Colors.white70)),
                ],
              ),
              duration: const Duration(seconds: 5),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.blue.shade800,
            ),
          );
          break;
        case 'permissionDenied':
          setState(() => _isScanning = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text('❌ USB Permission Denied',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text('Please accept the permission to use the NFC reader',
                      style: TextStyle(fontSize: 14)),
                  Text('Tap "Start NFC Scanner" to try again',
                      style: TextStyle(fontSize: 12, color: Colors.white70)),
                ],
              ),
              duration: const Duration(seconds: 6),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.red.shade800,
            ),
          );
          break;
        case 'usbError':
          setState(() => _isScanning = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('⚠️ USB Reader Error',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text('Error: ${call.arguments}',
                      style: const TextStyle(fontSize: 14)),
                  const Text('Check reader connection and try again',
                      style: TextStyle(fontSize: 12, color: Colors.white70)),
                ],
              ),
              duration: const Duration(seconds: 7),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.orange.shade800,
            ),
          );
          break;
        case 'deviceAttached':
          final Map<String, dynamic> device =
              call.arguments as Map<String, dynamic>;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('🔌 USB Device Connected',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text(
                      'Device ID: ${device["vendorId"]}:${device["productId"]}',
                      style: const TextStyle(fontSize: 14)),
                  const Text('Tap "Start NFC Scanner" to begin',
                      style: TextStyle(fontSize: 12, color: Colors.white70)),
                ],
              ),
              duration: const Duration(seconds: 5),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.blue.shade800,
            ),
          );
          break;
        case 'readerState':
          // Show the reader's current state
          final String state = call.arguments as String;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.usb, color: Colors.blue, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Reader Status',
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Colors.white)),
                        Text(state,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.white70)),
                      ],
                    ),
                  ),
                ],
              ),
              duration: const Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.blue.shade800,
            ),
          );
          break;
        case 'usbStatus':
          // Show USB/reader status updates
          final String status = call.arguments as String;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.info_outline,
                        color: Colors.blue, size: 20),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(status,
                        style: const TextStyle(color: Colors.white)),
                  ),
                ],
              ),
              duration: const Duration(seconds: 3),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.blue.shade800,
            ),
          );
          break;
        case 'deviceList':
          final List devices = call.arguments as List? ?? [];
          if (devices.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    Text('❌ No USB Devices',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    Text('Please connect your NFC reader',
                        style: TextStyle(fontSize: 14)),
                    Text('Expecting: ACR122U NFC Reader',
                        style: TextStyle(fontSize: 12, color: Colors.white70)),
                  ],
                ),
                duration: const Duration(seconds: 5),
                behavior: SnackBarBehavior.floating,
                backgroundColor: Colors.red.shade800,
              ),
            );
            break;
          }

          // Build a more detailed device summary
          final List<Map<String, dynamic>> deviceDetails = devices.map((d) {
            final m = d as Map<dynamic, dynamic>;
            return {
              'name': m["productName"]?.toString() ??
                  m["deviceName"]?.toString() ??
                  "Unknown device",
              'vid': m["vendorId"]?.toString() ?? "?",
              'pid': m["productId"]?.toString() ?? "?"
            };
          }).toList();

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('🔍 USB Devices Found: ${devices.length}',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  ...deviceDetails.map((d) => Text(
                      '${d['name']} (ID: ${d['vid']}:${d['pid']})',
                      style: const TextStyle(fontSize: 14))),
                  const Text('Ready to start scanning',
                      style: TextStyle(fontSize: 12, color: Colors.white70)),
                ],
              ),
              duration: const Duration(seconds: 6),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.blue.shade800,
            ),
          );
          break;
      }
      return null;
    });
  }

  bool _isValidEmail(String email) {
    final emailRegex = RegExp(r"^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}");
    return emailRegex.hasMatch(email);
  }

  Future<void> _confirmAndOpenUrl(String url) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Open in browser'),
        content: Text('This will open the website in your browser:\n$url'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Open')),
        ],
      ),
    );

    if (confirmed != true) return;

    final uri = Uri.parse(url);
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Could not open the link')));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error opening link: $e')));
      }
    }
  }

  Future<void> _onLoginPressed() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    setState(() {
      _emailError = null;
      _passwordError = null;
    });

    bool hasError = false;

    if (email.isEmpty) {
      _emailError = 'Email can\'t be empty';
      hasError = true;
    } else if (!_isValidEmail(email)) {
      _emailError = 'Please enter a valid email';
      hasError = true;
    }

    if (password.isEmpty) {
      _passwordError = 'Password can\'t be empty';
      hasError = true;
    }

    if (hasError) {
      setState(() {});
      return;
    }

    await _confirmAndOpenUrl('https://boldrocchi.zwillinglabs.com/login');
  }

  Future<void> _startNfcScanner() async {
    if (_isScanning) {
      setState(() => _isScanning = false);
      try {
        await _usbChannel.invokeMethod('stopScan');
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('NFC scanning stopped')));
      } catch (e) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error stopping scan: $e')));
      }
      return;
    }

    try {
      final res = await _usbChannel.invokeMethod('requestUsbPermission');
      if (res == true) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Requesting USB permission...')));
      }
    } on PlatformException catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Error: ${e.message}')));
      setState(() => _isScanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Login Container with Shadow
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.grey.withOpacity(0.2),
                          spreadRadius: 5,
                          blurRadius: 7,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Logo
                        Image.asset(
                          'assets/images/logo.png',
                          height: 80,
                          width: 80,
                        ),
                        const SizedBox(height: 20),
                        // User Login Text
                        const Text(
                          'User Login',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 30),
                        // Email TextField
                        TextField(
                          controller: _emailController,
                          decoration: InputDecoration(
                            hintText: 'name@company.com',
                            labelText: 'Email',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  BorderSide(color: Colors.grey.shade300),
                            ),
                          ),
                          keyboardType: TextInputType.emailAddress,
                        ),
                        // Email error message (shown after validation)
                        if (_emailError != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _emailError!,
                                style: const TextStyle(
                                    color: Colors.red, fontSize: 12),
                              ),
                            ),
                          ),
                        const SizedBox(height: 12),
                        // Password TextField
                        TextField(
                          controller: _passwordController,
                          decoration: InputDecoration(
                            hintText: 'Strong Password',
                            labelText: 'Password',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  BorderSide(color: Colors.grey.shade300),
                            ),
                          ),
                          obscureText: true,
                        ),
                        // Password error message
                        if (_passwordError != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8.0),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _passwordError!,
                                style: const TextStyle(
                                    color: Colors.red, fontSize: 12),
                              ),
                            ),
                          ),
                        // Forgot Password Link
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () {
                              // Add forgot password functionality
                            },
                            child: const Text(
                              'Forgot your password?',
                              style: TextStyle(
                                color: Colors.blue,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        // Login Button
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: _onLoginPressed,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF008DB9),
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            child: const Text(
                              'Log in',
                              style: TextStyle(
                                fontSize: 16,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  // Bottom Buttons
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => _confirmAndOpenUrl(
                              'https://boldrocchi.zwillinglabs.com/login'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Text(
                            'Open Website',
                            style: TextStyle(
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: _startNfcScanner,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          child: const Text(
                            'Start NFC Scanner',
                            style: TextStyle(
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

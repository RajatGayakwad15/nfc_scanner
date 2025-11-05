import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:nfc_manager/nfc_manager.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

// Global messenger key so snackbars are visible even when WebView has focus
final GlobalKey<ScaffoldMessengerState> scaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Set up WebView platform handlers
  if (WebViewPlatform.instance == null) {
    if (identical(0, 0.0)) {
      WebViewPlatform.instance = WebKitWebViewPlatform();
    } else {
      WebViewPlatform.instance = AndroidWebViewPlatform();
    }
  }

  // Check NFC availability
  bool isAvailable = await NfcManager.instance.isAvailable();

  runApp(MyApp(nfcAvailable: isAvailable));
}

class MyApp extends StatelessWidget {
  final bool nfcAvailable;

  const MyApp({super.key, required this.nfcAvailable});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NFC Scanner WebView',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: scaffoldMessengerKey,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1976D2)),
        useMaterial3: true,
      ),
      home: WebViewApp(nfcAvailable: nfcAvailable),
    );
  }
}

class WebViewApp extends StatefulWidget {
  final bool nfcAvailable;

  const WebViewApp({super.key, required this.nfcAvailable});

  @override
  State<WebViewApp> createState() => _WebViewAppState();
}

class _WebViewAppState extends State<WebViewApp> {
  late final WebViewController controller;
  bool isLoading = true;
  static const MethodChannel _usbChannel = MethodChannel('com.example.nfc/usb');
  String _lastDevice = '';

  @override
  void initState() {
    super.initState();
    _initializeWebView();
    _setupUsbMethodChannel();
    _initializeNFC();
  }

  void _setupUsbMethodChannel() {
    _usbChannel.setMethodCallHandler((call) async {
      final method = call.method;
      final args = call.arguments;

      switch (method) {
        case 'nfcData':
          final String data = args as String? ?? '';
          // Build JSON payload with last known device id and the uid
          final payload = jsonEncode({
            'device': _lastDevice.isNotEmpty ? _lastDevice : 'unknown',
            'uid': data,
          });

          setState(() {
            _lastNfcData = data;
          });

          _showSnackBar(payload);
          break;

        case 'permissionGranted':
          final Map map = args as Map? ?? {};
          // Use vendorId:productId as fallback identifier
          _lastDevice = 'VID:${map['vendorId']}:PID:${map['productId']}';
          _showSnackBar(
              'nfc connected - device permission granted: ${_lastDevice}');
          break;

        case 'permissionDenied':
          _showSnackBar('nfc connected - device permission denied');
          break;

        case 'deviceAttached':
          final Map map = args as Map? ?? {};
          // Keep a short device id handy. If MainActivity provides a name it will
          // appear in deviceList; otherwise use VID:PID as an identifier.
          _lastDevice = 'VID:${map['vendorId']}:PID:${map['productId']}';
          _showSnackBar('nfc connected - device attached: ${_lastDevice}');
          try {
            await _usbChannel.invokeMethod('requestUsbPermission');
          } catch (_) {}
          break;

        case 'deviceList':
          final List list = args as List? ?? [];
          if (list.isNotEmpty) {
            // Try to extract a human-friendly name from the first device
            try {
              final first = list.first as Map<dynamic, dynamic>;
              final name =
                  (first['productName'] ?? first['deviceName'])?.toString();
              if (name != null && name.isNotEmpty) _lastDevice = name;
            } catch (_) {}

            _showSnackBar('nfc connected - ${list.length} USB device(s) found');
          }
          break;

        case 'readerPowered':
          // Native code reports whether the reader is powered (true/false)
          final powered = args as bool? ?? false;
          setState(() => _readerPowered = powered);
          _showSnackBar('reader powered: $powered');
          break;

        case 'usbStatus':
          final String status = args?.toString() ?? '';
          _showSnackBar('nfc connected - status: $status');
          break;

        case 'usbError':
          final String err = args?.toString() ?? 'Unknown';
          _showSnackBar('nfc connected - error: $err');
          break;

        default:
          break;
      }

      return null;
    });
  }

  void _initializeWebView() {
    // Create platform-specific controller params
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else if (WebViewPlatform.instance is AndroidWebViewPlatform) {
      params = const PlatformWebViewControllerCreationParams();
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    controller = WebViewController.fromPlatformCreationParams(params)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            if (progress == 100) {
              setState(() {
                isLoading = false;
              });
            }
          },
          onPageStarted: (String url) {
            setState(() {
              isLoading = true;
            });
          },
          onPageFinished: (String url) {
            setState(() {
              isLoading = false;
            });
          },
          onWebResourceError: (WebResourceError error) {},
        ),
      )
      ..loadRequest(Uri.parse('https://boldrocchi.zwillinglabs.com/login'));
  }

  Future<void> _initializeNFC() async {
    // Try to start an NFC session regardless of the initial availability
    // This may succeed for some external USB readers that expose NFC via
    // Android APIs. If it fails, we'll show a snackbar so the user knows.
    _showSnackBar('Attempting to start NFC session...');
    try {
      NfcManager.instance.startSession(
        onDiscovered: (NfcTag tag) async {
          try {
            _showSnackBar('Card detected - Reading data...');

            final ndefTag = Ndef.from(tag);
            if (ndefTag == null) {
              final String tagId = tag.data.entries.first.value.first
                  .toRadixString(16)
                  .padLeft(2, '0');
              _showSnackBar('Card ID: $tagId');
              return;
            }

            final cachedMessage = ndefTag.cachedMessage;
            if (cachedMessage == null) {
              final String tagId = tag.data.entries.first.value.first
                  .toRadixString(16)
                  .padLeft(2, '0');
              _showSnackBar('Card ID: $tagId');
              return;
            }

            final records = cachedMessage.records;
            if (records.isEmpty) {
              final String tagId = tag.data.entries.first.value.first
                  .toRadixString(16)
                  .padLeft(2, '0');
              _showSnackBar('Card ID: $tagId');
              return;
            }

            // Process all records
            for (var record in records) {
              String tagData = '';

              if (record.typeNameFormat == NdefTypeNameFormat.nfcWellknown &&
                  record.type.length == 1 &&
                  record.type[0] == 0x54) {
                // Text record
                final String languageCode = String.fromCharCodes(
                    record.payload.sublist(1, 1 + record.payload[0]));
                final String text = String.fromCharCodes(
                    record.payload.sublist(1 + record.payload[0]));
                tagData = '$text (lang:$languageCode)';
              } else if (record.typeNameFormat ==
                      NdefTypeNameFormat.nfcWellknown &&
                  record.type.length == 1 &&
                  record.type[0] == 0x55) {
                // URI record
                final String uri =
                    String.fromCharCodes(record.payload.sublist(1));
                tagData = uri;
              } else {
                // For other types, just show the raw payload as hex
                tagData = record.payload
                    .map((e) => e.toRadixString(16).padLeft(2, '0'))
                    .join(' ');
              }

              _showSnackBar('Card Data: $tagData');
            }
          } catch (e) {
            _showSnackBar('Error reading card: $e');
          }
        },
        onError: (error) async =>
            _showSnackBar('Error with NFC device: $error'),
        // Note: startSession doesn't complete as a Future - the session runs
        // until stopSession() is called (or an error occurs).
      );
    } catch (e) {
      _showSnackBar('Failed to start NFC session: $e');
    }
  }

  void _showSnackBar(String message) {
    // Use the global scaffold messenger so snackbars appear above the WebView
    final snack = SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 3),
    );

    // If the ScaffoldMessenger is available show immediately, otherwise
    // schedule to show after the first frame (when MaterialApp/Scaffold should
    // have been built). This prevents the '_scaffolds.isNotEmpty' assertion
    // when called during initState.
    final messenger = scaffoldMessengerKey.currentState;
    if (messenger != null) {
      messenger.removeCurrentSnackBar();
      messenger.showSnackBar(snack);
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final messenger2 = scaffoldMessengerKey.currentState;
      if (messenger2 != null) {
        messenger2.removeCurrentSnackBar();
        messenger2.showSnackBar(snack);
      }
    });
  }

  @override
  void dispose() {
    NfcManager.instance.stopSession();
    super.dispose();
  }

  bool _isScanning = false;
  String _lastNfcData = '';
  bool _readerPowered = false;

  Future<void> _toggleNfcScanner() async {
    if (_isScanning) {
      setState(() => _isScanning = false);
      try {
        await _usbChannel.invokeMethod('stopScan');
        _showSnackBar('NFC scanning stopped');
      } catch (e) {
        _showSnackBar('Error stopping scan: $e');
      }
      return;
    }

    try {
      final res = await _usbChannel.invokeMethod('requestUsbPermission');
      if (res == true) {
        setState(() => _isScanning = true);
        _showSnackBar('Requesting USB permission...');
      }
    } on PlatformException catch (e) {
      _showSnackBar('Error: ${e.message}');
      setState(() => _isScanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            WebViewWidget(
              controller: controller,
            ),
            if (isLoading)
              Container(
                color: Colors.white,
                child: const Center(
                  child: CircularProgressIndicator(
                    color: Color(0xFF1976D2),
                  ),
                ),
              ),
            // Floating NFC button and info
            Positioned(
              bottom: 16,
              right: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (_lastNfcData.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.all(8),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: Colors.green.shade800,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.nfc, color: Colors.white, size: 20),
                          const SizedBox(width: 8),
                          Text(
                            'Last Card: ${_lastNfcData}',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),

                  // Reader powered indicator (always shown)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    margin: const EdgeInsets.only(bottom: 8),
                    decoration: BoxDecoration(
                      color: _readerPowered
                          ? Colors.green.shade700
                          : Colors.grey.shade700,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _readerPowered ? Icons.check_circle : Icons.power_off,
                          color: Colors.white,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _readerPowered
                              ? 'Reader: Powered'
                              : 'Reader: Not powered',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 12),
                        ),
                      ],
                    ),
                  ),

                  FloatingActionButton.extended(
                    onPressed: _toggleNfcScanner,
                    backgroundColor: _isScanning ? Colors.red : Colors.blue,
                    icon: Icon(_isScanning ? Icons.stop : Icons.nfc),
                    label: Text(_isScanning ? 'Stop Scanning' : 'Start NFC'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

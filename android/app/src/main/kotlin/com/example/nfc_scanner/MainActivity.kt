package com.example.nfc_scanner

import android.content.Context
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Handler
import android.os.Looper
import com.acs.smartcard.Reader
import com.acs.smartcard.ReaderException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Clean, single MainActivity implementation.
 * - Registers UsbPermissionReceiver
 * - Requests USB permission for ACS readers (vendorId 0x072f)
 * - Opens ACS Reader and polls for NFC card UID using APDU GET DATA (FF CA 00 00 00)
 * - Communicates events to Flutter over MethodChannel
 */
class MainActivity : FlutterActivity(), UsbPermissionListener {
    // Channel must match the Dart side in `login_screen.dart` (com.example.nfc/usb)
    private val CHANNEL = "com.example.nfc/usb"
    private lateinit var methodChannel: MethodChannel
    private var usbManager: UsbManager? = null
    private var reader: Reader? = null
    private var usbPermissionReceiver: UsbPermissionReceiver? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pollingThread: Thread? = null
    @Volatile private var pollingActive = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        invokeMethodOnMainThread("usbStatus", "Initializing USB manager...")

        usbManager = getSystemService(Context.USB_SERVICE) as? UsbManager
        if (usbManager == null) {
            invokeMethodOnMainThread("usbError", "Failed to get USB manager")
            return
        }
        invokeMethodOnMainThread("usbStatus", "USB manager initialized")

        // Create Reader instance (ACS SDK .aar should be in libs)
        try {
            invokeMethodOnMainThread("usbStatus", "Creating ACS reader instance...")
            reader = Reader(usbManager)
            if (reader != null) {
                invokeMethodOnMainThread("usbStatus", "ACS reader instance created successfully")
            } else {
                invokeMethodOnMainThread("usbError", "Reader instance is null after creation")
            }
        } catch (e: Exception) {
            invokeMethodOnMainThread("usbError", "Failed to create reader: ${e.message}")
            reader = null
        }

        // Initialize and register permission receiver
        initializePermissionReceiver()

        // Try to request USB permission immediately on startup. This helps when
        // the reader is already connected before the app launches.
        requestUsbPermission()

        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                // Accept both names used by Dart: requestUsbPermission and startScan
                "requestUsbPermission",
                "startScan" -> {
                    requestUsbPermission()
                    result.success(true)
                }
                "stopScan" -> {
                    stopPollingAndClose()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun initializePermissionReceiver() {
        if (usbPermissionReceiver == null) {
            usbPermissionReceiver = UsbPermissionReceiver()
            // Use the helper to register the receiver and set the listener
            usbPermissionReceiver?.register(this, this)
        }
    }

    private fun requestUsbPermission() {
        invokeMethodOnMainThread("usbStatus", "Scanning for USB devices...")

        val manager = usbManager
        if (manager == null) {
            invokeMethodOnMainThread("usbError", "USB manager is null")
            return
        }

        val devices = manager.deviceList
        if (devices.isEmpty()) {
            invokeMethodOnMainThread("usbError", "No USB devices found")
            return
        }

        // Send full device list to Flutter for debugging
        sendDeviceListToFlutter(devices)

        // Filter for ACS ACR122U (VID: 0x072f, PID: 0x2200)
        val acsReader =
                devices.values.firstOrNull { device ->
                    device.vendorId == 0x072f && device.productId == 0x2200
                }

        if (acsReader == null) {
            invokeMethodOnMainThread(
                    "usbError",
                    "ACR122U reader not found. Please ensure it's properly connected.\n" +
                            "Expected: VID=0x072f, PID=0x2200"
            )
            return
        }

        invokeMethodOnMainThread(
                "usbStatus",
                "Found ACR122U reader (VID: ${acsReader.vendorId}, PID: ${acsReader.productId})"
        )

        // Check if we already have permission
        if (manager.hasPermission(acsReader)) {
            invokeMethodOnMainThread("usbStatus", "Already have USB permission, connecting...")
            onPermissionGranted(acsReader)
            return
        }

        // Request permission if we don't have it
        invokeMethodOnMainThread("usbStatus", "Requesting USB permission...")
        usbPermissionReceiver?.requestPermission(this, acsReader)
    }

    private fun sendDeviceListToFlutter(deviceMap: Map<String, UsbDevice>) {
        try {
            val devices = ArrayList<Map<String, Any?>>()
            for ((_, device) in deviceMap) {
                val map =
                        mapOf(
                                "deviceName" to device.deviceName,
                                "vendorId" to device.vendorId,
                                "productId" to device.productId,
                                "manufacturerName" to (device.manufacturerName ?: ""),
                                "productName" to (device.productName ?: "")
                        )
                devices.add(map)
            }
            invokeMethodOnMainThread("deviceList", devices)
        } catch (e: Exception) {
            invokeMethodOnMainThread("usbError", "Error enumerating devices: ${e.message}")
        }
    }

    override fun onPermissionGranted(device: UsbDevice) {
        invokeMethodOnMainThread(
                "permissionGranted",
                mapOf("vendorId" to device.vendorId, "productId" to device.productId)
        )

        try {
            val r = reader
            if (r != null) {
                if (!r.isOpened) {
                    invokeMethodOnMainThread("usbStatus", "Opening device...")
                    r.open(device)
                    Thread.sleep(1000) // Give device time to initialize

                    // Power up the reader with retries and report status to Flutter
                    invokeMethodOnMainThread("usbStatus", "Powering up reader...")
                    var atr: ByteArray? = null
                    var powered = false
                    for (attempt in 1..3) {
                        try {
                            invokeMethodOnMainThread("usbStatus", "Power attempt #$attempt")
                            atr = r.power(0, Reader.CARD_WARM_RESET)
                            if (atr != null && atr.isNotEmpty()) {
                                powered = true
                                invokeMethodOnMainThread(
                                        "usbStatus",
                                        "Reader powered (attempt #$attempt)"
                                )
                                invokeMethodOnMainThread("readerPowered", true)
                                break
                            } else {
                                invokeMethodOnMainThread(
                                        "usbStatus",
                                        "Power attempt #$attempt returned empty ATR"
                                )
                            }
                        } catch (e: Exception) {
                            invokeMethodOnMainThread(
                                    "usbStatus",
                                    "Power attempt #$attempt failed: ${e.message}"
                            )
                        }
                        try {
                            Thread.sleep((300L * attempt)) // backoff
                        } catch (_: InterruptedException) {}
                    }

                    if (!powered) {
                        invokeMethodOnMainThread("usbError", "Power up failed after retries")
                        invokeMethodOnMainThread("readerPowered", false)
                        return
                    }

                    // Set slot protocol
                    try {
                        r.setProtocol(0, Reader.PROTOCOL_T0 or Reader.PROTOCOL_T1)
                        invokeMethodOnMainThread("usbStatus", "Reader protocol set")
                    } catch (e: Exception) {
                        invokeMethodOnMainThread("usbError", "Protocol set failed: ${e.message}")
                        invokeMethodOnMainThread("readerPowered", false)
                        return
                    }

                    // Try to read card UID immediately after powering and protocol set
                    val slot = 0
                    val responseBuffer = ByteArray(256)
                    val getUid =
                            byteArrayOf(
                                    0xFF.toByte(),
                                    0xCA.toByte(),
                                    0x00.toByte(),
                                    0x00.toByte(),
                                    0x00.toByte()
                            )
                    var uidRead = false
                    try {
                        val len =
                                r.transmit(
                                        slot,
                                        getUid,
                                        getUid.size,
                                        responseBuffer,
                                        responseBuffer.size
                                )
                        if (len > 2) {
                            val uidBytes = responseBuffer.copyOfRange(0, len - 2)
                            val uid = uidBytes.joinToString(":") { String.format("%02X", it) }
                            invokeMethodOnMainThread("usbStatus", "Card UID read: $uid")
                            invokeMethodOnMainThread("nfcData", uid)
                            invokeMethodOnMainThread("readerPowered", true)
                            uidRead = true
                        } else {
                            invokeMethodOnMainThread(
                                    "usbError",
                                    "Card UID read failed (response too short)"
                            )
                        }
                    } catch (e: Exception) {
                        invokeMethodOnMainThread("usbError", "Card UID read error: ${e.message}")
                    }
                    if (!uidRead) {
                        invokeMethodOnMainThread("readerPowered", false)
                    }

                    invokeMethodOnMainThread("usbStatus", "Reader initialized successfully")
                }
                // Optionally, you can still start polling for card changes if needed
                // startPolling()
            } else {
                invokeMethodOnMainThread("usbError", "Reader instance is null")
            }
        } catch (e: ReaderException) {
            invokeMethodOnMainThread("usbError", e.message ?: "Reader error")
        } catch (e: Exception) {
            invokeMethodOnMainThread("usbError", e.message ?: "Unknown error opening reader")
        }
    }

    override fun onPermissionDenied(device: UsbDevice) {
        invokeMethodOnMainThread("permissionDenied", null)
    }

    override fun onDeviceAttached(device: UsbDevice) {
        // If an ACS device is attached, try to request permission
        if (device.vendorId == 0x072f) requestUsbPermission()
        // Notify Flutter that a device was attached
        invokeMethodOnMainThread(
                "deviceAttached",
                mapOf("vendorId" to device.vendorId, "productId" to device.productId)
        )
    }

    private fun startPolling() {
        if (pollingActive) {
            invokeMethodOnMainThread("usbStatus", "Polling already active")
            return
        }

        invokeMethodOnMainThread("usbStatus", "Starting card polling...")
        pollingActive = true
        pollingThread =
                Thread {
                    val slot = 0
                    val responseBuffer = ByteArray(512)
                    var lastState = -1

                    while (pollingActive) {
                        try {
                            val r = reader
                            if (r == null || !r.isOpened()) {
                                invokeMethodOnMainThread("usbError", "Reader not ready")
                                Thread.sleep(500)
                                continue
                            }

                            // Check card status
                            val state =
                                    try {
                                        r.getState(slot)
                                    } catch (e: Exception) {
                                        invokeMethodOnMainThread(
                                                "usbError",
                                                "Card status check failed: ${e.message}"
                                        )
                                        Thread.sleep(500)
                                        continue
                                    }

                            // Only report state changes
                            if (state != lastState) {
                                lastState = state
                                invokeMethodOnMainThread("readerState", getReaderState(state))

                                if (state and Reader.CARD_PRESENT == Reader.CARD_PRESENT) {
                                    invokeMethodOnMainThread(
                                            "usbStatus",
                                            "Card detected, reading..."
                                    )

                                    try {
                                        // Power up the card
                                        val atr = r.power(slot, Reader.CARD_WARM_RESET)
                                        if (atr == null || atr.isEmpty()) {
                                            invokeMethodOnMainThread(
                                                    "usbError",
                                                    "Card power up failed"
                                            )
                                            continue
                                        }

                                        Thread.sleep(100)

                                        // Set protocol
                                        r.setProtocol(
                                                slot,
                                                Reader.PROTOCOL_T0 or Reader.PROTOCOL_T1
                                        )

                                        // APDU to get UID
                                        val getUid =
                                                byteArrayOf(
                                                        0xFF.toByte(),
                                                        0xCA.toByte(),
                                                        0x00.toByte(),
                                                        0x00.toByte(),
                                                        0x00.toByte()
                                                )

                                        val len =
                                                r.transmit(
                                                        slot,
                                                        getUid,
                                                        getUid.size,
                                                        responseBuffer,
                                                        responseBuffer.size
                                                )

                                        if (len > 2) {
                                            val uidBytes = responseBuffer.copyOfRange(0, len - 2)
                                            val uid =
                                                    uidBytes.joinToString(":") {
                                                        String.format("%02X", it)
                                                    }
                                            invokeMethodOnMainThread("cardPresent", "Card found!")
                                            invokeMethodOnMainThread("nfcData", uid)
                                        }
                                    } catch (e: Exception) {
                                        invokeMethodOnMainThread(
                                                "usbError",
                                                "Card communication error: ${e.message}"
                                        )
                                    } finally {
                                        try {
                                            r.power(slot, Reader.CARD_POWER_DOWN)
                                        } catch (_: Exception) {}
                                    }
                                } else if (state and Reader.CARD_ABSENT == Reader.CARD_ABSENT) {
                                    invokeMethodOnMainThread("usbStatus", "Waiting for card...")
                                }
                            }

                            Thread.sleep(100) // Poll every 100ms
                        } catch (ie: InterruptedException) {
                            break
                        } catch (e: Exception) {
                            invokeMethodOnMainThread("usbError", "Polling error: ${e.message}")
                            Thread.sleep(500)
                        }
                    }
                }
                        .apply { start() }
    }

    private fun getReaderState(state: Int): String {
        val states = mutableListOf<String>()
        if (state and Reader.CARD_UNKNOWN != 0) states.add("Unknown")
        if (state and Reader.CARD_ABSENT != 0) states.add("No Card")
        if (state and Reader.CARD_PRESENT != 0) states.add("Card Present")
        if (state and Reader.CARD_SWALLOWED != 0) states.add("Card Swallowed")
        if (state and Reader.CARD_POWERED != 0) states.add("Card Powered")
        if (state and Reader.CARD_NEGOTIABLE != 0) states.add("Ready to Negotiate")
        if (state and Reader.CARD_SPECIFIC != 0) states.add("Specific Mode")
        return if (states.isEmpty()) "State: $state" else states.joinToString(", ")
    }

    private fun stopPollingAndClose() {
        pollingActive = false
        try {
            pollingThread?.interrupt()
        } catch (_: Exception) {}
        pollingThread = null
        try {
            reader?.let { if (it.isOpened()) it.close() }
        } catch (e: Exception) {
            // ignore
        }
    }

    private fun invokeMethodOnMainThread(method: String, arguments: Any?) {
        mainHandler.post {
            try {
                methodChannel.invokeMethod(method, arguments)
            } catch (_: Exception) {}
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        stopPollingAndClose()
        try {
            usbPermissionReceiver?.unregister(this)
        } catch (_: Exception) {}
    }
}

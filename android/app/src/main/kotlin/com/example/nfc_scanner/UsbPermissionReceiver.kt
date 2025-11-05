package com.example.nfc_scanner

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.util.Log

interface UsbPermissionListener {
    fun onPermissionGranted(device: UsbDevice)
    fun onPermissionDenied(device: UsbDevice)
    fun onDeviceAttached(device: UsbDevice)
}

class UsbPermissionReceiver : BroadcastReceiver() {
    private var listener: UsbPermissionListener? = null

    companion object {
        const val ACTION_USB_PERMISSION = "com.example.nfc_scanner.USB_PERMISSION"
        const val TAG = "UsbPermissionReceiver"
    }

    fun register(context: Context, listener: UsbPermissionListener) {
        this.listener = listener
        val filter =
                IntentFilter().apply {
                    addAction(ACTION_USB_PERMISSION)
                    addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
                    addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
                }
        context.registerReceiver(this, filter)
    }

    fun unregister(context: Context) {
        context.unregisterReceiver(this)
        listener = null
    }

    fun requestPermission(context: Context, device: UsbDevice) {
        val usbManager = context.getSystemService(Context.USB_SERVICE) as UsbManager
        val pendingIntent =
                PendingIntent.getBroadcast(
                        context,
                        0,
                        Intent(ACTION_USB_PERMISSION),
                        PendingIntent.FLAG_IMMUTABLE
                )
        usbManager.requestPermission(device, pendingIntent)
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_USB_PERMISSION -> {
                synchronized(this) {
                    val device = intent.getParcelableExtra<UsbDevice>(UsbManager.EXTRA_DEVICE)
                    if (device != null) {
                        if (intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)) {
                            Log.d(TAG, "Permission granted for device: ${device.deviceName}")
                            listener?.onPermissionGranted(device)
                        } else {
                            Log.d(TAG, "Permission denied for device: ${device.deviceName}")
                            listener?.onPermissionDenied(device)
                        }
                    } else {
                        Log.e(TAG, "Device is null")
                    }
                }
            }
            UsbManager.ACTION_USB_DEVICE_ATTACHED -> {
                val device = intent.getParcelableExtra<UsbDevice>(UsbManager.EXTRA_DEVICE)
                if (device != null) {
                    Log.d(TAG, "Device attached: ${device.deviceName}")
                    listener?.onDeviceAttached(device)
                } else {
                    Log.e(TAG, "Attached device is null")
                }
            }
            UsbManager.ACTION_USB_DEVICE_DETACHED -> {
                Log.d(TAG, "Device detached")
            }
        }
    }
}

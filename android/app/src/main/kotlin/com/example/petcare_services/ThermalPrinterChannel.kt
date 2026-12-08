package com.example.petcare_services

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/** Sends one raster receipt at a time to a user-selected paired RFCOMM printer. */
internal class ThermalPrinterChannel(
    private val activity: MainActivity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "petwork/thermal_printer")
    private val worker = Executors.newSingleThreadExecutor()
    private val timeouts = Executors.newSingleThreadScheduledExecutor()
    private val activeSocket = AtomicReference<BluetoothSocket?>()
    private val serialPort = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private var pairingResult: MethodChannel.Result? = null
    private var busy = false
    @Volatile private var closed = false

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun permitted() = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
        activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pairedPrinters" -> {
                when {
                    permitted() -> pairedPrinters(result)
                    pairingResult != null -> result.error("busy", "A Bluetooth permission request is already open.", null)
                    else -> {
                        pairingResult = result
                        activity.requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), permissionRequest)
                    }
                }
            }
            "openBluetoothSettings" -> {
                activity.startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
                result.success(null)
            }
            "print" -> print(call.argument("address"), call.argument("receipt"), result)
            else -> result.notImplemented()
        }
    }

    fun onPermissionResult(requestCode: Int) {
        if (requestCode != permissionRequest) return
        val result = pairingResult ?: return
        pairingResult = null
        if (permitted()) {
            pairedPrinters(result)
        } else {
            result.error("permission", "Allow Nearby devices to use the Bluetooth printer.", null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun adapter(result: MethodChannel.Result): BluetoothAdapter? {
        val adapter = activity.getSystemService(BluetoothManager::class.java)?.adapter
        if (adapter == null) {
            result.error("unavailable", "Bluetooth is unavailable on this Android device.", null)
            return null
        }
        if (!adapter.isEnabled) {
            result.error("disabled", "Turn on Bluetooth and try again.", null)
            return null
        }
        return adapter
    }

    @SuppressLint("MissingPermission")
    private fun pairedPrinters(result: MethodChannel.Result) {
        try {
            val adapter = adapter(result) ?: return
            result.success(adapter.bondedDevices
                .filter { it.type != BluetoothDevice.DEVICE_TYPE_LE }
                .map { mapOf("address" to it.address, "name" to (it.name ?: it.address)) }
                .sortedBy { it["name"]?.lowercase() })
        } catch (_: SecurityException) {
            result.error("permission", "Allow Nearby devices to use the Bluetooth printer.", null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun print(address: String?, receipt: ByteArray?, result: MethodChannel.Result) {
        if (address == null || receipt == null || receipt.isEmpty() || receipt.size > 512 * 1024) {
            result.error("invalid_receipt", "This receipt could not be prepared for the printer.", null)
            return
        }
        if (!permitted()) {
            result.error("permission", "Allow Nearby devices by selecting the printer again.", null)
            return
        }
        if (busy) {
            result.error("busy", "A bill is already being sent to the printer.", null)
            return
        }
        val device = try {
            val adapter = adapter(result) ?: return
            adapter.bondedDevices.firstOrNull { it.address == address }
        } catch (_: SecurityException) {
            result.error("permission", "Allow Nearby devices by selecting the printer again.", null)
            return
        }
        if (device == null) {
            result.error("not_paired", "Pair this printer in Android Bluetooth settings.", null)
            return
        }

        busy = true
        worker.execute {
            var error: String? = null
            var startedWriting = false
            try {
                device.createRfcommSocketToServiceRecord(serialPort).use { socket ->
                    activeSocket.set(socket)
                    if (closed) throw IOException("Printer channel closed")
                    val timeout = timeouts.schedule({ closeSocket(socket) }, 30, TimeUnit.SECONDS)
                    try {
                        socket.connect()
                        val output = socket.outputStream
                        startedWriting = true
                        for (offset in receipt.indices step 1024) {
                            output.write(receipt, offset, minOf(1024, receipt.size - offset))
                            Thread.sleep(12)
                        }
                        output.flush()
                        // flush() does not wait for the bytes to leave the
                        // phone, and closing the socket drops what is still
                        // queued: the cut command at the very end. Without
                        // it the printer only cuts after its idle timeout.
                        Thread.sleep(1000)
                    } finally {
                        timeout.cancel(false)
                        activeSocket.compareAndSet(socket, null)
                    }
                }
            } catch (_: SecurityException) {
                error = "Bluetooth printer permission was lost. Select the printer again."
            } catch (_: IOException) {
                error = if (startedWriting) "The connection was interrupted. Check the receipt before reprinting."
                    else "Could not connect to the selected printer. Check its power and Bluetooth connection."
            } catch (_: InterruptedException) {
                error = "Printing was interrupted."
                Thread.currentThread().interrupt()
            }
            activity.runOnUiThread {
                busy = false
                if (!closed) {
                    if (error == null) result.success(null)
                    else result.error("printer_connection", error, null)
                }
            }
        }
    }

    private fun closeSocket(socket: BluetoothSocket?) {
        try {
            socket?.close()
        } catch (_: IOException) {
            // Closing the socket also interrupts a blocked connection attempt.
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        pairingResult?.error("unavailable", "The printer screen was closed.", null)
        pairingResult = null
        closeSocket(activeSocket.getAndSet(null))
        worker.shutdownNow()
        timeouts.shutdownNow()
    }

    private companion object {
        const val permissionRequest = 12504
    }
}

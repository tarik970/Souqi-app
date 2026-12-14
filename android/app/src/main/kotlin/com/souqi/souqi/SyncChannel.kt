package com.souqi.souqi

import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.net.InetAddress
import java.net.NetworkInterface
import java.util.ArrayDeque
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * The "souqi/sync" method channel and the "souqi/sync/nsd" event channel —
 * the Android half of lib/core/sync/sync_platform.dart (app 1.4, several
 * devices in one shop; docs/sync-design.md §2.1, §2.2, §3.6):
 *
 *  - what the shop's Wi-Fi looks like from this device: its own private
 *    addresses, the gateway (the Hub, when the Hub's phone runs the
 *    hotspot),
 *  - the Hub's name on the network (mDNS through NsdManager): registering
 *    it on the Hub, looking for it on the other devices,
 *  - the Hub's foreground service ([HubService]),
 *  - Android 17's local-network permission,
 *  - keeping this app's sockets on the Wi-Fi when Android has made mobile
 *    data the default network (a router without internet).
 *
 * Registered on the MAIN engine only (MainActivity): the background worker
 * never syncs.
 *
 * THIS FILE OPENS NO SOCKET. The sockets are Dart's, in one place
 * (lib/core/sync/lan.dart), and only ever to private addresses; what is
 * found here is never trusted — whatever answers must still pass the
 * handshake. NsdManager's mDNS is the system's, on the local link.
 *
 * Every method can be called twice: "already registered", "not running",
 * "not discovering" are not errors.
 */
class SyncChannel(
    private val context: Context,
    messenger: BinaryMessenger,
    /** MainActivity's runtime-permission request (one at a time). */
    private val askPermissions: (Array<String>, (Boolean) -> Unit) -> Unit,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val channel = MethodChannel(messenger, NAME)
    private val nsdChannel = EventChannel(messenger, NSD_EVENTS)
    private val main = Handler(Looper.getMainLooper())

    /** The interface list is read off the main thread. */
    private val io: ExecutorService = Executors.newSingleThreadExecutor()
    private var disposed = false

    // Everything below is touched on the main thread only.

    /** The Dart side's listener on the event channel, while it listens. */
    private var events: EventChannel.EventSink? = null

    private var registration: NsdManager.RegistrationListener? = null
    private var advert: Advert? = null

    /** The name Android registered (it renames on a clash); null until then. */
    private var advertName: String? = null

    /** The "nsdRegister" call Android has not answered yet. */
    private var pendingRegistration: MethodChannel.Result? = null

    private var discovery: NsdManager.DiscoveryListener? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private val toResolve = ArrayDeque<PendingResolve>()

    /** The resolve in flight, if any; a stopped search forgets it. */
    private var activeResolve: Any? = null

    private var wifiCallback: ConnectivityManager.NetworkCallback? = null
    private var boundNetwork: Network? = null

    private data class Advert(val name: String, val port: Int, val txt: Map<String, String>)

    private class PendingResolve(val info: NsdServiceInfo, val tries: Int)

    init {
        channel.setMethodCallHandler(this)
        nsdChannel.setStreamHandler(this)
    }

    /**
     * The engine is going (the activity was closed): with it go the Dart
     * sockets, so nothing here may keep promising a Hub.
     */
    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        nsdChannel.setStreamHandler(null)
        events = null
        stopDiscovery()
        unregister()
        bindToWifi(false)
        HubService.stop(context)
        io.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "networkInfo" -> background(result, ::networkInfo)
            "nsdRegister" -> register(call, result)
            "nsdUnregister" -> {
                unregister()
                result.success(null)
            }
            "nsdDiscoverStart" -> startDiscovery(result)
            "nsdDiscoverStop" -> {
                stopDiscovery()
                result.success(null)
            }
            "hubServiceStart" -> {
                val title = call.argument<String>("title") ?: ""
                val text = call.argument<String>("text") ?: ""
                val channelName = call.argument<String>("channelName")
                HubService.start(context, title, text, channelName) { problem ->
                    if (problem == null) {
                        result.success(null)
                    } else {
                        result.error(HUB_SERVICE_FAILED, problem, null)
                    }
                }
            }
            "hubServiceUpdate" -> result.success(
                HubService.update(
                    call.argument<String>("title") ?: "",
                    call.argument<String>("text") ?: "",
                ),
            )
            "hubServiceStop" -> {
                HubService.stop(context)
                result.success(null)
            }
            "localNetworkPermission" ->
                localNetworkPermission(call.argument<Boolean>("request") == true, result)
            "bindToWifi" -> try {
                result.success(bindToWifi(call.argument<Boolean>("on") == true))
            } catch (e: RuntimeException) {
                result.error(FAILED, e.toString(), null)
            }
            else -> result.notImplemented()
        }
    }

    /** Runs [work] off the main thread and answers with its value. */
    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        try {
            io.execute {
                try {
                    val value = work()
                    main.post { result.success(value) }
                } catch (e: Exception) {
                    main.post { result.error(FAILED, e.toString(), null) }
                }
            }
        } catch (e: RejectedExecutionException) {
            result.error(FAILED, e.toString(), null)
        }
    }

    // ---- The network as this device sees it -----------------------------

    private val connectivity: ConnectivityManager?
        get() = context.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    private val wifiManager: WifiManager?
        get() = context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager

    /**
     * {wifi, hotspot, addresses, gateway, model, sdk}.
     *
     * Only LOCAL networks count — Wi-Fi, a hotspot this phone runs,
     * Ethernet. Mobile data is left out by KIND, not by address: operators
     * hand phones private addresses too (10.x), and the subnet probe must
     * never walk an operator's network.
     *
     * Android's "active network" is not asked: on a Wi-Fi without internet
     * that is mobile data.
     */
    private fun networkInfo(): Map<String, Any?> {
        val addresses = LinkedHashSet<String>()
        // The interfaces of mobile data and of VPNs: never ours.
        val foreign = HashSet<String>()
        var local = false
        var gateway: String? = null
        var wifiClient = false
        val manager = connectivity
        if (manager != null) {
            try {
                @Suppress("DEPRECATION")
                for (network in manager.allNetworks) {
                    val capabilities = manager.getNetworkCapabilities(network) ?: continue
                    val link = manager.getLinkProperties(network) ?: continue
                    val wifi = capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                    val lan = (wifi || capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) &&
                        !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                        !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
                    if (!lan) {
                        link.interfaceName?.let(foreign::add)
                        continue
                    }
                    local = true
                    for (linkAddress in link.linkAddresses) {
                        privateIpv4(linkAddress.address)?.let(addresses::add)
                    }
                    if (wifi) {
                        wifiClient = true
                        if (gateway == null) gateway = defaultGateway(link)
                    }
                }
            } catch (_: RuntimeException) {
                // No ACCESS_NETWORK_STATE (it is declared), or a vendor's
                // own failure: the interface list below still answers.
            }
        }
        if (wifiClient && gateway == null) gateway = dhcpGateway()

        // A hotspot this phone runs is not a "network" to its own apps: it
        // is found among the interfaces, by name (wlan0, ap0, swlan0,
        // softap0, wl0.1 …). An address there that no network above
        // reported means this phone is the access point.
        var hotspot = false
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces()
            while (interfaces != null && interfaces.hasMoreElements()) {
                val candidate = interfaces.nextElement()
                val name = candidate.name ?: continue
                if (name in foreign || !WIFI_INTERFACE.matches(name)) continue
                if (!candidate.isUp || candidate.isLoopback || candidate.isPointToPoint) continue
                for (interfaceAddress in candidate.interfaceAddresses) {
                    val address = privateIpv4(interfaceAddress.address) ?: continue
                    if (addresses.add(address)) hotspot = true
                }
            }
        } catch (_: Exception) {
            // SocketException: the interface went away while it was read.
        }

        return mapOf(
            "wifi" to (local || hotspot),
            "hotspot" to hotspot,
            "addresses" to addresses.toList(),
            "gateway" to gateway,
            "model" to deviceModel(),
            "sdk" to Build.VERSION.SDK_INT,
        )
    }

    /** The IPv4 default gateway of [link], when it is a private address. */
    private fun defaultGateway(link: LinkProperties): String? {
        for (route in link.routes) {
            if (!route.isDefaultRoute) continue
            privateIpv4(route.gateway)?.let { return it }
        }
        return null
    }

    /**
     * A Wi-Fi whose DHCP lease names no route (seen on routers set up
     * without a WAN): the gateway the lease gave, else the DHCP server
     * itself — on a phone's hotspot that is the phone.
     */
    private fun dhcpGateway(): String? = try {
        @Suppress("DEPRECATION")
        val lease = wifiManager?.dhcpInfo
        if (lease == null) null else littleEndianIpv4(lease.gateway) ?: littleEndianIpv4(lease.serverAddress)
    } catch (_: RuntimeException) {
        null
    }

    private fun littleEndianIpv4(value: Int): String? {
        if (value == 0) return null
        val bytes = byteArrayOf(
            value.toByte(),
            (value shr 8).toByte(),
            (value shr 16).toByte(),
            (value shr 24).toByte(),
        )
        return try {
            privateIpv4(InetAddress.getByAddress(bytes))
        } catch (_: Exception) {
            null
        }
    }

    /**
     * [address] as text when it is IPv4 and private — 10/8, 172.16/12,
     * 192.168/16, 169.254/16, the only ranges the app ever talks to.
     */
    private fun privateIpv4(address: InetAddress?): String? {
        if (address !is Inet4Address) return null
        if (!address.isSiteLocalAddress && !address.isLinkLocalAddress) return null
        return address.hostAddress
    }

    /** "Samsung SM-A145F": what the owner sees in the device list. */
    private fun deviceModel(): String {
        val maker = (Build.MANUFACTURER ?: "").trim()
        val model = (Build.MODEL ?: "").trim()
        if (maker.isEmpty() || model.startsWith(maker, ignoreCase = true)) return model
        return maker.replaceFirstChar { it.uppercaseChar() } + " " + model
    }

    // ---- The Hub's name on the network (mDNS) ---------------------------

    private val nsd: NsdManager?
        get() = context.getSystemService(Context.NSD_SERVICE) as? NsdManager

    /**
     * Registers `_souqi._tcp` under the given name and answers with the
     * name Android gave it (a second service of that name on the network is
     * renamed "name (2)"). The same registration twice is answered at once.
     */
    private fun register(call: MethodCall, result: MethodChannel.Result) {
        val name = call.argument<String>("name")
        val port = call.argument<Int>("port")
        if (name.isNullOrEmpty() || port == null || port !in 1..65535) {
            result.error(NSD_ARGUMENT, "a name and a port are needed", null)
            return
        }
        val txt = LinkedHashMap<String, String>()
        call.argument<Map<Any?, Any?>>("txt")?.forEach { (key, value) ->
            if (key is String && value != null) txt[key] = value.toString()
        }
        val manager = nsd
        if (manager == null) {
            result.error(NSD_UNAVAILABLE, "this device has no NsdManager", null)
            return
        }
        val wanted = Advert(name, port, txt)
        val known = advertName
        if (wanted == advert && known != null) {
            result.success(known)
            return
        }
        unregister()

        val info: NsdServiceInfo
        try {
            info = NsdServiceInfo().apply {
                serviceName = name
                serviceType = SERVICE_TYPE
                setPort(port)
                for ((key, value) in txt) setAttribute(key, value)
            }
        } catch (e: RuntimeException) {
            // A TXT key or value mDNS does not take.
            result.error(NSD_ARGUMENT, e.toString(), null)
            return
        }
        val listener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(registered: NsdServiceInfo) {
                val given = registered.serviceName ?: name
                main.post {
                    if (registration === this) advertName = given
                    if (pendingRegistration === result) {
                        pendingRegistration = null
                        result.success(given)
                    }
                }
            }

            override fun onRegistrationFailed(failed: NsdServiceInfo, errorCode: Int) {
                main.post {
                    if (registration === this) {
                        registration = null
                        advert = null
                        advertName = null
                    }
                    if (pendingRegistration === result) {
                        pendingRegistration = null
                        result.error(NSD_REGISTER_FAILED, "NsdManager error $errorCode", errorCode)
                    }
                }
            }

            override fun onServiceUnregistered(unregistered: NsdServiceInfo) {}

            override fun onUnregistrationFailed(failed: NsdServiceInfo, errorCode: Int) {}
        }
        registration = listener
        advert = wanted
        advertName = null
        pendingRegistration = result
        try {
            manager.registerService(info, NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (e: RuntimeException) {
            registration = null
            advert = null
            pendingRegistration = null
            result.error(NSD_REGISTER_FAILED, e.toString(), null)
        }
    }

    private fun unregister() {
        // A registration Android has not answered yet is answered here: its
        // listener may never be called once it is taken back.
        pendingRegistration?.error(NSD_REGISTER_FAILED, "taken back before Android answered", null)
        pendingRegistration = null
        val listener = registration ?: return
        registration = null
        advert = null
        advertName = null
        try {
            nsd?.unregisterService(listener)
        } catch (_: RuntimeException) {
            // "listener not registered": the registration had failed.
        }
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        events = sink
    }

    /** Nobody listens any more: a search nobody hears is stopped. */
    override fun onCancel(arguments: Any?) {
        events = null
        stopDiscovery()
    }

    private fun emit(event: Map<String, Any?>) {
        events?.success(event)
    }

    /**
     * Looks for `_souqi._tcp` and reports every service on the event
     * channel: {event: "found", name, host, hosts, port, txt} once it is
     * resolved, {event: "lost", name} when it goes. Holds the Wi-Fi
     * multicast lock meanwhile — without it many phones filter the mDNS
     * answers out — and gives it back in [stopDiscovery], whatever happens.
     */
    private fun startDiscovery(result: MethodChannel.Result) {
        if (discovery != null) {
            result.success(true)
            return
        }
        val manager = nsd
        if (manager == null) {
            result.error(NSD_UNAVAILABLE, "this device has no NsdManager", null)
            return
        }
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) {}

            override fun onDiscoveryStopped(serviceType: String) {}

            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                main.post {
                    if (discovery !== this) return@post
                    // Never started, so there is nothing to stop.
                    discovery = null
                    toResolve.clear()
                    releaseMulticastLock()
                    events?.error(NSD_DISCOVERY_FAILED, "NsdManager error $errorCode", errorCode)
                }
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {}

            override fun onServiceFound(found: NsdServiceInfo) {
                main.post {
                    if (discovery !== this) return@post
                    toResolve.addLast(PendingResolve(found, 0))
                    resolveNext()
                }
            }

            override fun onServiceLost(lost: NsdServiceInfo) {
                main.post {
                    if (discovery !== this) return@post
                    val name = lost.serviceName
                    toResolve.removeAll { it.info.serviceName == name }
                    emit(mapOf("event" to "lost", "name" to name))
                }
            }
        }
        acquireMulticastLock()
        discovery = listener
        try {
            manager.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
            result.success(true)
        } catch (e: RuntimeException) {
            discovery = null
            releaseMulticastLock()
            result.error(NSD_DISCOVERY_FAILED, e.toString(), null)
        }
    }

    private fun stopDiscovery() {
        val listener = discovery
        discovery = null
        toResolve.clear()
        activeResolve = null
        if (listener != null) {
            try {
                nsd?.stopServiceDiscovery(listener)
            } catch (_: RuntimeException) {
                // "listener not registered": it had not started yet.
            }
        }
        releaseMulticastLock()
    }

    /**
     * ONE resolve at a time. Before Android 14 NsdManager fails a second
     * resolve while one is running (FAILURE_ALREADY_ACTIVE), and every
     * version wants a new listener per resolve; so what was found waits in
     * [toResolve]. A resolve that never answers is given up after
     * [RESOLVE_PATIENCE_MS] so that one vanished service cannot block the
     * queue.
     *
     * The old `resolveService` is used on every version: it still works on
     * Android 14+, where its replacement is a subscription that would need
     * its own bookkeeping for no gain here.
     */
    private fun resolveNext() {
        if (activeResolve != null || discovery == null) return
        val manager = nsd ?: return
        val pending = toResolve.pollFirst() ?: return
        val token = Any()
        activeResolve = token
        val session = discovery

        // Once per resolve, and only while it is still the one in flight: a
        // late answer after the patience ran out, or after the search was
        // stopped, changes nothing.
        fun finish(act: () -> Unit) {
            main.post {
                if (activeResolve !== token) return@post
                activeResolve = null
                if (discovery === session) act()
                resolveNext()
            }
        }

        val listener = object : NsdManager.ResolveListener {
            override fun onServiceResolved(resolved: NsdServiceInfo) {
                val event = foundEvent(resolved)
                finish { emit(event) }
            }

            override fun onResolveFailed(failed: NsdServiceInfo, errorCode: Int) {
                finish {
                    if (errorCode == NsdManager.FAILURE_ALREADY_ACTIVE && pending.tries < RESOLVE_RETRIES) {
                        main.postDelayed({
                            if (discovery === session) {
                                toResolve.addLast(PendingResolve(pending.info, pending.tries + 1))
                                resolveNext()
                            }
                        }, RESOLVE_RETRY_MS)
                    }
                }
            }
        }
        try {
            @Suppress("DEPRECATION")
            manager.resolveService(pending.info, listener)
        } catch (_: RuntimeException) {
            finish {}
            return
        }
        main.postDelayed({ finish {} }, RESOLVE_PATIENCE_MS)
    }

    private fun foundEvent(info: NsdServiceInfo): Map<String, Any?> {
        val hosts = privateHosts(info)
        val txt = HashMap<String, String>()
        try {
            for ((key, value) in info.attributes) {
                txt[key] = if (value == null) "" else String(value, Charsets.UTF_8)
            }
        } catch (_: RuntimeException) {
        }
        return mapOf(
            "event" to "found",
            "name" to info.serviceName,
            // Null when the service announced no private IPv4 address.
            "host" to hosts.firstOrNull(),
            "hosts" to hosts,
            "port" to info.port,
            "txt" to txt,
        )
    }

    /**
     * The private IPv4 addresses a resolved service announced. Android 13+
     * may hand out an IPv6 link-local address first; from Android 14 the
     * whole list is there to pick the IPv4 one from.
     */
    private fun privateHosts(info: NsdServiceInfo): List<String> {
        val all = ArrayList<InetAddress>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            try {
                all.addAll(info.hostAddresses)
            } catch (_: RuntimeException) {
            }
        }
        @Suppress("DEPRECATION")
        info.host?.let(all::add)
        return all.mapNotNull(::privateIpv4).distinct()
    }

    private fun acquireMulticastLock() {
        if (multicastLock?.isHeld == true) return
        try {
            multicastLock = wifiManager?.createMulticastLock("souqi:nsd")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (_: RuntimeException) {
            // The search still works on most phones without it.
        }
    }

    private fun releaseMulticastLock() {
        try {
            multicastLock?.let { if (it.isHeld) it.release() }
        } catch (_: RuntimeException) {
        }
        multicastLock = null
    }

    // ---- Android 17: the local-network permission ------------------------

    /**
     * "notNeeded", "granted" or "denied".
     *
     * ACCESS_LOCAL_NETWORK (a runtime permission of the "Nearby devices"
     * group, Android 17 / API 37) is enforced only for apps that TARGET
     * API 37. Below that Android grants LAN access with INTERNET and says
     * not to declare or request it — so this answers "notNeeded" until
     * BOTH the phone and the build's targetSdk are 37 or more. From then
     * on the manifest must declare it (see the note in AndroidManifest.xml):
     * a build that forgot answers "denied", because Android will block
     * every LAN socket, and says so in the log.
     *
     * A string constant, not Manifest.permission.*: the build compiles
     * against an SDK that does not have the name yet.
     */
    private fun localNetworkPermission(request: Boolean, result: MethodChannel.Result) {
        val needed = Build.VERSION.SDK_INT >= API_LOCAL_NETWORK &&
            context.applicationInfo.targetSdkVersion >= API_LOCAL_NETWORK
        if (!needed) {
            result.success("notNeeded")
            return
        }
        if (context.checkSelfPermission(ACCESS_LOCAL_NETWORK) == PackageManager.PERMISSION_GRANTED) {
            result.success("granted")
            return
        }
        if (!declared(ACCESS_LOCAL_NETWORK)) {
            Log.w(TAG, "targetSdk >= 37 without $ACCESS_LOCAL_NETWORK in the manifest: the LAN is blocked")
            result.success("denied")
            return
        }
        if (!request) {
            result.success("denied")
            return
        }
        try {
            askPermissions(arrayOf(ACCESS_LOCAL_NETWORK)) { granted ->
                result.success(if (granted) "granted" else "denied")
            }
        } catch (e: RuntimeException) {
            result.error(FAILED, e.toString(), null)
        }
    }

    private fun declared(permission: String): Boolean = try {
        val info = context.packageManager.getPackageInfo(
            context.packageName,
            PackageManager.GET_PERMISSIONS,
        )
        info.requestedPermissions?.contains(permission) == true
    } catch (_: Exception) {
        false
    }

    // ---- Keeping the app's sockets on the Wi-Fi ---------------------------

    /**
     * On a Wi-Fi WITHOUT internet (the usual shop router, or another
     * phone's hotspot with its data off) Android keeps mobile data as the
     * default network, and a socket that names no network is routed
     * there — a connection to 192.168.1.20 then leaves through the
     * operator and never arrives. Binding the PROCESS to the Wi-Fi network
     * sends every socket of the app (Dart's included) over the Wi-Fi and
     * nowhere else; the app uses the network for nothing but the shop's
     * devices, so nothing is lost.
     *
     * While on, the binding follows the Wi-Fi: taken when it connects,
     * cleared when it is lost (a binding to a network that is gone would
     * break every socket). Answers whether a Wi-Fi network is bound NOW.
     *
     * Not for a phone that is on one Wi-Fi and runs a hotspot for the shop
     * at the same time: its hotspot side would be cut off. The Hub does not
     * need it at all — it only answers.
     */
    private fun bindToWifi(on: Boolean): Boolean {
        val manager = connectivity ?: return false
        if (!on) {
            wifiCallback?.let {
                try {
                    manager.unregisterNetworkCallback(it)
                } catch (_: RuntimeException) {
                }
            }
            wifiCallback = null
            if (boundNetwork != null) {
                boundNetwork = null
                try {
                    manager.bindProcessToNetwork(null)
                } catch (_: RuntimeException) {
                }
            }
            return false
        }
        if (wifiCallback == null) {
            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    main.post {
                        if (wifiCallback !== this) return@post
                        // (Android also says this once for the Wi-Fi that was
                        // already there when the callback was registered: it
                        // is bound by then, and nothing has changed.)
                        val before = boundNetwork
                        bind(manager, network)
                        if (boundNetwork != before) tellWifiChanged()
                    }
                }

                override fun onLost(network: Network) {
                    main.post {
                        if (wifiCallback !== this || boundNetwork != network) return@post
                        boundNetwork = null
                        try {
                            manager.bindProcessToNetwork(null)
                        } catch (_: RuntimeException) {
                        }
                        // Another Wi-Fi may already be up.
                        currentWifi(manager)?.let { bind(manager, it) }
                        tellWifiChanged()
                    }
                }
            }
            val request = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                // A shop's Wi-Fi need not lead anywhere.
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .build()
            manager.registerNetworkCallback(request, callback)
            wifiCallback = callback
        }
        if (boundNetwork == null) currentWifi(manager)?.let { bind(manager, it) }
        return boundNetwork != null
    }

    private fun bind(manager: ConnectivityManager, network: Network) {
        if (boundNetwork == network) return
        try {
            if (manager.bindProcessToNetwork(network)) boundNetwork = network
        } catch (_: RuntimeException) {
        }
    }

    /**
     * The Wi-Fi came or went (app 1.4.5): the Dart side looks for the main
     * device again at once instead of at its next turn. Whether a Wi-Fi is
     * bound now goes with it. A hint and nothing more — nobody waits for an
     * answer, and a Dart side that is not listening drops it.
     */
    private fun tellWifiChanged() {
        if (disposed) return
        try {
            channel.invokeMethod("wifiChanged", boundNetwork != null)
        } catch (_: RuntimeException) {
        }
    }

    /** The Wi-Fi network this phone is a client of, if any (never a VPN). */
    private fun currentWifi(manager: ConnectivityManager): Network? = try {
        @Suppress("DEPRECATION")
        manager.allNetworks.firstOrNull { network ->
            val capabilities = manager.getNetworkCapabilities(network)
            capabilities != null &&
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                !capabilities.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        }
    } catch (_: RuntimeException) {
        null
    }

    companion object {
        const val NAME = "souqi/sync"
        const val NSD_EVENTS = "souqi/sync/nsd"

        private const val TAG = "SouqiSync"

        /** The Hub's service type; the name is `souqi-<shop>` (from Dart). */
        private const val SERVICE_TYPE = "_souqi._tcp"

        private const val RESOLVE_RETRIES = 3
        private const val RESOLVE_RETRY_MS = 300L
        private const val RESOLVE_PATIENCE_MS = 5000L

        /** Android 17. Written out: the compile SDK has no name for it yet. */
        private const val API_LOCAL_NETWORK = 37
        private const val ACCESS_LOCAL_NETWORK = "android.permission.ACCESS_LOCAL_NETWORK"

        private const val FAILED = "FAILED"
        private const val NSD_ARGUMENT = "NSD_ARGUMENT"
        private const val NSD_UNAVAILABLE = "NSD_UNAVAILABLE"
        private const val NSD_REGISTER_FAILED = "NSD_REGISTER_FAILED"
        private const val NSD_DISCOVERY_FAILED = "NSD_DISCOVERY_FAILED"
        private const val HUB_SERVICE_FAILED = "HUB_SERVICE_FAILED"

        /**
         * Wi-Fi and hotspot interfaces by name: wlan0, wlan1, swlan0
         * (Samsung's hotspot), ap0, softap0, wl0.1, wifi0, ap_br_wlan2.
         * Mobile data (rmnet…, ccmni…), VPNs (tun…), USB and Bluetooth
         * tethering and Wi-Fi Direct (p2p…) do not match.
         */
        private val WIFI_INTERFACE = Regex("^(wlan|swlan|softap|ap|wl|wifi)[0-9a-z_.\\-]*$")
    }
}

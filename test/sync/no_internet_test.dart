// THE TEST THE OWNER ASKED FOR: "the app makes no non-LAN connections".
//
// The promise printed in the app is "Souqi only talks to devices in your
// shop; it never connects to the internet." (docs/sync-design.md, Decisions
// Q16). It is kept by construction — ONE file, lib/core/sync/lan.dart, may
// open a socket, and it refuses every address outside the private ranges
// (test/core/sync/lan_test.dart) — and this test is what keeps the
// construction true:
//
//  STATIC (here):  no other file under lib/ mentions a socket, an HTTP
//                  client or server, a WebSocket or a name lookup; no
//                  network package is declared; the Kotlin side has no
//                  connection of its own.
//  DYNAMIC (the group at the bottom): the running app opens no socket
//                  while it is on its own, and only private addresses are
//                  ever bound or called once it shares a shop — also when
//                  the phone, the Wi-Fi or a stranger on it lies about
//                  where the Hub is.
//
// If this test fails on your change: the connection belongs in lan.dart,
// behind LanAddress.isPrivate — or not in the app.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:souqi/app_root.dart';
import 'package:souqi/config/device_gate.dart';
import 'package:souqi/core/providers.dart';
import 'package:souqi/core/security/code_cipher.dart';
import 'package:souqi/core/sync/discovery.dart';
import 'package:souqi/core/sync/lan.dart';
import 'package:souqi/core/sync/sync_keys.dart';
import 'package:souqi/core/sync/sync_platform.dart';
import 'package:souqi/core/utils/shop_clock.dart';
import 'package:souqi/data/sync/sync_runtime.dart';
import 'package:souqi/features/sync/sync_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../core/licensing/license_test_kit.dart';
import '../core/sync/fake_sync_platform.dart';
import '../data/db_test_utils.dart';
import 'simulator.dart';

/// The one file that may open and accept connections.
const String lanFile = 'lib/core/sync/lan.dart';

/// What may not appear in Dart code outside [lanFile]. Comments do not
/// count; string literals DO (an import is one).
final Map<String, RegExp> dartForbidden = {
  'Socket.connect': RegExp(r'Socket\s*\.\s*connect\b'),
  'Socket.startConnect': RegExp(r'Socket\s*\.\s*startConnect\b'),
  'ServerSocket.bind': RegExp(r'ServerSocket\s*\.\s*bind\b'),
  'RawSocket': RegExp('RawSocket'),
  'RawServerSocket': RegExp('RawServerSocket'),
  'RawDatagramSocket': RegExp('RawDatagramSocket'),
  'RawSynchronousSocket': RegExp('RawSynchronousSocket'),
  'SecureSocket': RegExp('SecureSocket'),
  'SecureServerSocket': RegExp('SecureServerSocket'),
  'HttpClient': RegExp('HttpClient'),
  'HttpServer': RegExp('HttpServer'),
  'WebSocket': RegExp('WebSocket'),
  'InternetAddress.lookup': RegExp(r'InternetAddress\s*\.\s*lookup\b'),
  'dart:html': RegExp('dart:html'),
  'package:http': RegExp('package:http'),
  'package:dio': RegExp('package:dio'),
  'package:web_socket_channel': RegExp('package:web_socket_channel'),
  // Flutter's own ways to fetch from a URL.
  'NetworkImage': RegExp('NetworkImage'),
  'Image.network': RegExp(r'Image\s*\.\s*network\b'),
  'NetworkAssetBundle': RegExp('NetworkAssetBundle'),
};

/// The only entries of [dartForbidden] that [lanFile] itself may contain.
const Set<String> lanAllowed = {'Socket.connect', 'ServerSocket.bind'};

/// What may not appear in the Android code. A Bluetooth socket
/// (`BluetoothSocket`) is the printer and is fine.
final Map<String, RegExp> kotlinForbidden = {
  'HttpURLConnection': RegExp('HttpURLConnection'),
  'HttpsURLConnection': RegExp('HttpsURLConnection'),
  'URL(': RegExp(r'\bURL\s*\('),
  'OkHttp': RegExp('OkHttp'),
  'java.net.Socket': RegExp(r'java\.net\.Socket'),
  'ServerSocket(': RegExp(r'(?<![A-Za-z])ServerSocket\s*\('),
  'Socket(': RegExp(r'(?<![A-Za-z])Socket\s*\('),
  'DatagramSocket': RegExp('DatagramSocket'),
  'WebView': RegExp('WebView'),
};

/// Package names that must not be declared in pubspec.yaml …
const Set<String> forbiddenPackages = {
  'http',
  'http2',
  'dio',
  'web_socket',
  'web_socket_channel',
  'web_socket_client',
  'socket_io_client',
  'grpc',
  'retrofit',
  'chopper',
  'graphql',
  'graphql_flutter',
  'mqtt_client',
  'connectivity',
  'connectivity_plus',
  'network_info_plus',
  'internet_connection_checker',
  'internet_connection_checker_plus',
  'nsd',
  'bonsoir',
  'multicast_dns',
  'wifi_iot',
  'google_mobile_ads',
  'cached_network_image',
  'webview_flutter',
  'flutter_inappwebview',
  'in_app_update',
  'in_app_review',
  'upgrader',
};

/// … and prefixes of them.
const List<String> forbiddenPackagePrefixes = [
  'firebase_',
  'cloud_',
  'sentry',
  'google_sign_in',
  'supabase',
  'appwrite',
  'amplify_',
  'onesignal',
  'datadog',
  'bugsnag',
  'mixpanel',
  'amplitude',
  'posthog',
  'facebook_',
  'appsflyer',
];

bool _isIdentifier(int c) =>
    (c >= 0x30 && c <= 0x39) ||
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    c == 0x5F ||
    c == 0x24;

class _Context {
  _Context.code({this.interpolation = false})
      : quote = '',
        triple = false,
        raw = false;

  _Context.string(this.quote, {required this.triple, required this.raw})
      : interpolation = false;

  /// Empty for code.
  final String quote;
  final bool triple;
  final bool raw;

  /// Code inside `${ … }` of a string.
  final bool interpolation;
  int braces = 0;

  bool get isCode => quote.isEmpty;
}

/// [source] with every comment (`//`, `///`, `/* */`, nested too) turned
/// into spaces — line breaks kept, so line numbers stay. Strings are
/// followed (also raw, multi-line and with `${}` inside), so that `//` in
/// a string — "souqi://pair" — does not hide the rest of its line.
/// Good for Dart and close enough for Kotlin.
String stripComments(String source) {
  final out = StringBuffer();
  final stack = <_Context>[_Context.code()];
  var i = 0;
  while (i < source.length) {
    final context = stack.last;
    final c = source[i];
    if (context.isCode) {
      if (source.startsWith('//', i)) {
        while (i < source.length && source[i] != '\n') {
          out.write(' ');
          i++;
        }
        continue;
      }
      if (source.startsWith('/*', i)) {
        var depth = 0;
        while (i < source.length) {
          if (source.startsWith('/*', i)) {
            depth++;
            out.write('  ');
            i += 2;
          } else if (source.startsWith('*/', i)) {
            depth--;
            out.write('  ');
            i += 2;
            if (depth == 0) break;
          } else {
            out.write(source[i] == '\n' ? '\n' : ' ');
            i++;
          }
        }
        continue;
      }
      if (c == '"' || c == "'") {
        final raw = i > 0 &&
            source[i - 1] == 'r' &&
            (i < 2 || !_isIdentifier(source.codeUnitAt(i - 2)));
        final triple = source.startsWith(c * 3, i);
        stack.add(_Context.string(c, triple: triple, raw: raw));
        final length = triple ? 3 : 1;
        out.write(source.substring(i, i + length));
        i += length;
        continue;
      }
      if (c == '{') {
        context.braces++;
      } else if (c == '}') {
        if (context.braces == 0 && context.interpolation) {
          stack.removeLast();
        } else if (context.braces > 0) {
          context.braces--;
        }
      }
      out.write(c);
      i++;
      continue;
    }
    // Inside a string.
    if (!context.raw && c == r'\' && i + 1 < source.length) {
      out.write(source.substring(i, i + 2));
      i += 2;
      continue;
    }
    if (!context.raw && source.startsWith(r'${', i)) {
      stack.add(_Context.code(interpolation: true));
      out.write(r'${');
      i += 2;
      continue;
    }
    final closing = context.triple ? context.quote * 3 : context.quote;
    if (source.startsWith(closing, i)) {
      stack.removeLast();
      out.write(closing);
      i += closing.length;
      continue;
    }
    // A one-line string that did not end on its line: start over there
    // rather than read the rest of the file as a string.
    if (!context.triple && c == '\n') stack.removeLast();
    out.write(c);
    i++;
  }
  return out.toString();
}

/// "file:line: what — the line" for every match of [patterns] in [source],
/// comments left out.
List<String> findings(
  String file,
  String source,
  Map<String, RegExp> patterns,
) {
  final original = source.split('\n');
  final code = stripComments(source);
  // Matched on the whole text, not line by line: the formatter is free to
  // put `Socket` and `.connect(` on two lines.
  final hits = <(int, String)>[];
  for (final entry in patterns.entries) {
    final lines = <int>{};
    for (final match in entry.value.allMatches(code)) {
      final line = '\n'.allMatches(code.substring(0, match.start)).length;
      if (lines.add(line)) hits.add((line, entry.key));
    }
  }
  hits.sort((a, b) => a.$1.compareTo(b.$1));
  return [
    for (final (line, what) in hits)
      '$file:${line + 1}: $what — ${original[line].trim()}',
  ];
}

/// Every file under [root] ending in one of [extensions], as
/// forward-slash paths relative to the project.
List<String> filesUnder(String root, List<String> extensions) {
  final directory = Directory(root);
  if (!directory.existsSync()) return const [];
  return [
    for (final entity in directory.listSync(recursive: true))
      if (entity is File && extensions.any(entity.path.endsWith))
        entity.path.replaceAll('\\', '/'),
  ]..sort();
}

void main() {
  group('static', () {
    group('the scanner', () {
      test('comments are not code', () {
        expect(findings('x.dart', '// HttpClient()\n', dartForbidden), isEmpty);
        expect(findings('x.dart', '/// See [HttpClient].\nvar a = 1;\n',
            dartForbidden), isEmpty);
        expect(
            findings('x.dart', 'var a = 1; /* Socket.connect(x) */ var b = 2;',
                dartForbidden),
            isEmpty);
        expect(
            findings('x.dart', '/* a /* nested */ HttpClient() */\nvar a = 1;',
                dartForbidden),
            isEmpty);
        expect(
            findings('x.dart', '/*\n * WebSocket\n */\nvar a = 1;\n',
                dartForbidden),
            isEmpty);
      });

      test('code is code, and the line is named', () {
        expect(
          findings('lib/a.dart', 'var a = 1;\nfinal c = HttpClient();\n',
              dartForbidden),
          ['lib/a.dart:2: HttpClient — final c = HttpClient();'],
        );
        expect(
            findings('x.dart', 'await Socket.connect(host, 80);',
                dartForbidden),
            hasLength(1));
        expect(
            findings('x.dart', 'await Socket\n    .connect(host, 80);',
                dartForbidden),
            ['x.dart:1: Socket.connect — await Socket'],
            reason: 'the formatter may break the line before the dot');
        expect(findings('x.dart', 'await io.Socket . connect(h, 1);',
            dartForbidden), hasLength(1));
        expect(
            findings('x.dart', 'final s = await RawSocket.connect(h, 1);',
                dartForbidden),
            hasLength(2)); // RawSocket and Socket.connect
        expect(findings('x.dart', "import 'package:http/http.dart';",
            dartForbidden), hasLength(1));
        expect(findings('x.dart', "import 'dart:html';", dartForbidden),
            hasLength(1));
        expect(findings('x.dart', 'Image.network(url)', dartForbidden),
            hasLength(1));
      });

      test('"//" inside a string does not hide the rest of the line', () {
        expect(
          findings('x.dart',
              "const p = 'souqi://pair?'; final c = HttpClient();",
              dartForbidden),
          hasLength(1),
        );
        expect(
          findings('x.dart',
              'const p = "http://x"; final c = HttpClient(); // why',
              dartForbidden),
          hasLength(1),
        );
        expect(
          findings('x.dart',
              "const p = r'\\//'; final c = HttpClient();", dartForbidden),
          hasLength(1),
        );
        expect(
          findings('x.dart',
              "final p = 'a\${b /* c */}//d'; final c = HttpClient();",
              dartForbidden),
          hasLength(1),
        );
        expect(
          findings('x.dart',
              "final p = '''\n// not a comment\n'''; var s = WebSocket;\n",
              dartForbidden),
          ['x.dart:3: WebSocket — \'\'\'; var s = WebSocket;'],
        );
        expect(
          findings('x.dart', "final p = 'it\\'s // fine'; HttpServer.bind();",
              dartForbidden),
          hasLength(1),
        );
      });

      test('a comment after a string is still a comment', () {
        expect(
          findings('x.dart', "const p = 'souqi://pair?'; // HttpClient",
              dartForbidden),
          isEmpty,
        );
      });

      test('Kotlin: the printer\'s Bluetooth socket is not a network socket',
          () {
        expect(
            findings(
                'P.kt',
                'val s: BluetoothSocket = device.createRfcommSocketToServiceRecord(id)\n'
                    'val t = BluetoothServerSocket(x)\n',
                kotlinForbidden),
            isEmpty);
        expect(findings('P.kt', 'val s = Socket("10.0.0.1", 80)',
            kotlinForbidden), hasLength(1));
        expect(findings('P.kt', 'val s = java.net.Socket()',
            kotlinForbidden), isNotEmpty);
        expect(findings('P.kt', 'val u = URL("http://x")', kotlinForbidden),
            hasLength(1));
        expect(findings('P.kt', 'val u = parseURL(x)', kotlinForbidden),
            isEmpty);
        expect(findings('P.kt', '// WebView\nval a = 1', kotlinForbidden),
            isEmpty);
      });
    });

    test('nothing under lib/ but lan.dart can open a connection', () {
      final files = filesUnder('lib', const ['.dart']);
      expect(files.length, greaterThan(100),
          reason: 'run from the project root');
      expect(files, contains(lanFile));
      final found = <String>[];
      for (final file in files) {
        if (file == lanFile) continue;
        found.addAll(
            findings(file, File(file).readAsStringSync(), dartForbidden));
      }
      if (found.isNotEmpty) {
        fail('Only $lanFile may open a connection, and only to the shop\'s '
            'own network. Found elsewhere:\n  ${found.join('\n  ')}');
      }
    });

    test('lan.dart itself: connect and bind, and nothing else that talks',
        () {
      final source = File(lanFile).readAsStringSync();
      final present = <String>{
        for (final entry in dartForbidden.entries)
          if (findings(lanFile, source, {entry.key: entry.value}).isNotEmpty)
            entry.key,
      };
      // Both are really there — which also proves the patterns match the
      // way the code is written.
      expect(present, lanAllowed);
      // One way out, and it is the one behind the address check.
      expect(
          findings(lanFile, source,
              {'connect': dartForbidden['Socket.connect']!}),
          hasLength(1));
      // Never the wildcard address.
      final wildcard = findings(lanFile, source, {
        'anyIPv4': RegExp('anyIPv4'),
        'anyIPv6': RegExp('anyIPv6'),
        '0.0.0.0 as a string': RegExp(r'''['"]0\.0\.0\.0['"]'''),
        ':: as a string': RegExp(r'''['"]::['"]'''),
      });
      expect(wildcard, isEmpty);
    });

    test('the loopback test switch is never turned on in lib/', () {
      final found = <String>[];
      final assignment = {
        'allowLoopbackForTests = …': RegExp(r'allowLoopbackForTests\s*=[^=]'),
      };
      for (final file in filesUnder('lib', const ['.dart'])) {
        found.addAll(
            findings(file, File(file).readAsStringSync(), assignment));
      }
      // Its declaration, with the value false, and nothing else.
      expect(found, hasLength(1), reason: found.join('\n'));
      expect(found.single, startsWith('$lanFile:'));
      expect(found.single,
          endsWith('static bool allowLoopbackForTests = false;'));
    });

    test('pubspec.yaml declares no network package', () {
      final declared = <String>{};
      var inDependencies = false;
      for (final line in File('pubspec.yaml').readAsLinesSync()) {
        if (line.isEmpty || line.trimLeft().startsWith('#')) continue;
        if (!line.startsWith(' ')) {
          inDependencies = line.startsWith('dependencies:') ||
              line.startsWith('dev_dependencies:') ||
              line.startsWith('dependency_overrides:');
          continue;
        }
        if (!inDependencies) continue;
        final match = RegExp(r'^  ([A-Za-z0-9_]+)\s*:').firstMatch(line);
        if (match != null) declared.add(match.group(1)!);
      }
      // The parsing works: these are known to be there.
      expect(declared, containsAll(['sqflite', 'cryptography', 'flutter']));
      final bad = [
        for (final name in declared)
          if (forbiddenPackages.contains(name) ||
              forbiddenPackagePrefixes.any(name.startsWith))
            name,
      ];
      expect(bad, isEmpty,
          reason: 'network packages have no place in an app that '
              'never connects to the internet');
    });

    test('the Android side opens no connection either', () {
      final files =
          filesUnder('android/app/src/main/kotlin', const ['.kt', '.java']);
      expect(files, isNotEmpty, reason: 'run from the project root');
      final found = <String>[];
      for (final file in files) {
        found.addAll(
            findings(file, File(file).readAsStringSync(), kotlinForbidden));
      }
      if (found.isNotEmpty) {
        fail('The Android code may not open connections (the Bluetooth '
            'printer socket aside). Found:\n  ${found.join('\n  ')}');
      }
    });
  });

  // ==========================================================================
  // THE DYNAMIC HALF: the app's own start-up and its own sync runtime, run
  // with every socket call of dart:io caught (IOOverrides). No call gets
  // through to the network — each is written down and refused — so what is
  // tested is exactly WHERE the app would have connected or listened.
  // ==========================================================================
  group('dynamic', () {
    setUpAll(sqfliteFfiInit);
    tearDown(() {
      DeviceGate.reset();
      ShopClock.reset();
    });

    test('a shop that never paired opens no socket at all: not when the '
        'app starts, not when it sells, and no sync runs', () async {
      final database = await openTestDb();
      addTearDown(database.close);
      final calls = await _recordSockets(() async {
        // The app's own start (the licence check, the device's role…).
        await AppStart.load(
          database,
          keys: InMemoryKeyStore(),
          platform: FakeLicensePlatform(),
        );
        expect(DeviceGate.isPaired, isFalse);
        final platform = FakeSyncPlatform();
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(database),
            // As in the real app's scope.
            syncOnProvider.overrideWithValue(true),
            syncPlatformProvider.overrideWithValue(platform),
            syncKeyStoreProvider.overrideWithValue(MemorySyncKeyStore()),
          ],
        );
        addTearDown(container.dispose);
        expect(container.read(syncRuntimeProvider), isNull);
        // What the status chip listens to.
        final status = container.listen(syncStatusProvider, (_, _) {});
        addTearDown(status.close);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(status.read().value?.phase, SyncPhase.off);
        // A sale.
        final tea = await insertProduct(database.db, name: 'Tea');
        final invoice = await insertInvoice(database.db, invoiceNo: 1);
        await insertInvoiceItem(database.db, invoiceId: invoice, productId: tea);
        await Future<void>.delayed(const Duration(milliseconds: 200));
        // Nothing was asked of the phone's network side either.
        expect(platform.calls, isEmpty);
      });
      expect(calls.connects, isEmpty);
      expect(calls.binds, isEmpty);
    });

    test('the main device listens on private addresses only — a public one '
        'the phone reports is never bound', () async {
      final sim = await Sim.open();
      addTearDown(sim.close);
      final platform = FakeSyncPlatform()
        ..info = const LanNetworkInfo(
          wifi: true,
          // Mobile data's address among the Wi-Fi's.
          addresses: ['192.168.1.20', '8.8.8.8', '100.64.3.2', '10.0.0.5'],
        );
      final calls = await _recordSockets(() async {
        final hub = HubRuntime(
          db: sim.hub.db,
          keys: MemorySyncKeyStore(),
          platform: platform,
          appVersion: Sim.appVersion,
          factory: databaseFactoryFfi,
          workDir: () async => Directory.systemTemp,
          maxDevices: () async => 3,
          shopName: () async => 'Shop',
        );
        await hub.start();
        await hub.openPairing();
        await hub.stop();
      });
      expect(calls.binds, isNotEmpty, reason: 'the recorder works');
      expect(calls.binds.toSet(), {'192.168.1.20', '10.0.0.5'});
      expect(calls.connects, isEmpty, reason: 'a Hub never calls out');
    });

    test('a client only ever calls private addresses — whatever the Wi-Fi '
        'announces, whatever it remembers, wherever it searches', () async {
      final sim = await Sim.open();
      addTearDown(sim.close);
      final client = await sim.join('Counter 2');
      // What it remembers of the Hub is a public address (a database that
      // was tampered with)…
      await client.db.update(
        'sync_state',
        {'value': '93.184.216.34:48621'},
        where: "key = 'hub_address'",
      );
      // …and somebody on the Wi-Fi announces the shop at public addresses.
      final identity = await client.identity();
      final platform = FakeSyncPlatform()
        ..info = const LanNetworkInfo(
          wifi: true,
          addresses: ['192.168.43.7'],
          gateway: '192.168.43.1',
        )
        ..announced.add(
          NsdService(
            name: HubDiscovery.serviceNameFor(
              _hex(identity.shopId!),
            ),
            host: '8.8.4.4',
            hosts: const ['8.8.4.4', '1.1.1.1', '192.168.43.9'],
            port: 48621,
          ),
        );
      final calls = await _recordSockets(() async {
        final runtime = ClientRuntime(
          db: client.db,
          keys: MemorySyncKeyStore(),
          platform: platform,
          appVersion: Sim.appVersion,
          retryFirst: const Duration(milliseconds: 20),
          retryMax: const Duration(milliseconds: 40),
          searchFor: const Duration(seconds: 4),
        );
        await runtime.start();
        // One whole search: remembered address, mDNS, gateway, the walk.
        final end = DateTime.now().add(const Duration(seconds: 20));
        while (runtime.status.phase != SyncPhase.offline &&
            DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        await runtime.stop();
      });
      expect(calls.connects, isNotEmpty, reason: 'the recorder works');
      for (final host in calls.connects) {
        final address = InternetAddress.tryParse(host);
        expect(address, isNotNull, reason: '"$host" is a name, not an address');
        expect(LanAddress.isPrivate(address!), isTrue,
            reason: 'the app tried to reach $host');
      }
      expect(calls.connects, contains('192.168.43.1'),
          reason: 'the gateway was asked');
      expect(calls.binds, isEmpty, reason: 'a client never listens');
    });
  });
}

String _hex(List<int> bytes) =>
    [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

/// Runs [body] with every socket call of dart:io written down and refused.
Future<({List<String> connects, List<String> binds})> _recordSockets(
  Future<void> Function() body,
) async {
  final connects = <String>[];
  final binds = <String>[];
  String name(Object? host) =>
      host is InternetAddress ? host.address : '$host';
  await IOOverrides.runZoned(
    body,
    socketConnect: (host, port, {sourceAddress, sourcePort = 0, timeout}) {
      connects.add(name(host));
      throw const SocketException('no sockets in this test');
    },
    socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) {
      connects.add(name(host));
      throw const SocketException('no sockets in this test');
    },
    serverSocketBind: (address, port,
        {backlog = 0, v6Only = false, shared = false}) {
      binds.add(name(address));
      throw const SocketException('no sockets in this test');
    },
  );
  return (connects: connects, binds: binds);
}

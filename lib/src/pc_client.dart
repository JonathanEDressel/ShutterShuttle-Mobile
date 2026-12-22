// Talking to ShutterShuttle on the PC: the same little HTTP API the phone web page uses.
//
// Before the app sends the access key anywhere it checks who it's talking to: /hello answers a random challenge with
// an HMAC of the key, which only the paired PC can do. So the key never goes to a stranger that happens to have the
// PC's old address on some other Wi-Fi.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bonsoir/bonsoir.dart';
import 'package:crypto/crypto.dart';

const serviceType = '_shuttershuttle._tcp';

class PcError implements Exception {
  PcError(this.message, {this.expired = false, this.offline = false});
  final String message;
  final bool expired; // the PC made a new link: pair again
  final bool offline; // couldn't reach the PC
  @override
  String toString() => message;
}

/// Where the PC is and the key from its QR code.
class Pairing {
  Pairing({required this.host, required this.port, required this.key, this.pcId = '', this.pcName = ''});

  final String host;
  final int port;
  final String key;
  final String pcId;
  final String pcName;

  /// Reads the link in ShutterShuttle's QR code, e.g. http://192.168.1.20:8765/?k=abc123
  static Pairing? fromLink(String text) {
    final uri = Uri.tryParse(text.trim());
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https')) || uri.host.isEmpty) return null;
    final key = uri.queryParameters['k'] ?? '';
    if (key.isEmpty) return null;
    return Pairing(host: uri.host, port: uri.hasPort ? uri.port : 8765, key: key);
  }

  Pairing copyWith({String? host, int? port, String? pcId, String? pcName}) => Pairing(
    host: host ?? this.host,
    port: port ?? this.port,
    key: key,
    pcId: pcId ?? this.pcId,
    pcName: pcName ?? this.pcName,
  );

  Map<String, dynamic> toJson() => {'host': host, 'port': port, 'key': key, 'pcId': pcId, 'pcName': pcName};

  static Pairing fromJson(Map<String, dynamic> j) => Pairing(
    host: j['host'] as String,
    port: j['port'] as int,
    key: j['key'] as String,
    pcId: (j['pcId'] ?? '') as String,
    pcName: (j['pcName'] ?? '') as String,
  );
}

class Hello {
  Hello(this.id, this.name, this.version);
  final String id;
  final String name;
  final String version;
}

/// Something the PC is sharing with the phone ("Send to phone" on the PC).
class OutItem {
  OutItem(this.id, this.kind, this.name, this.size, this.type, this.text);
  final String id;
  final String kind; // file | text
  final String name;
  final int size;
  final String type;
  final String text;
  bool get isImage => type.startsWith('image/');
  bool get isVideo => type.startsWith('video/');

  static OutItem fromJson(Map<String, dynamic> j) => OutItem(
    '${j['id']}',
    '${j['kind']}',
    '${j['name'] ?? ''}',
    (j['size'] as num?)?.toInt() ?? 0,
    '${j['type'] ?? ''}',
    '${j['text'] ?? ''}',
  );
}

String _nonce() {
  final r = Random.secure();
  return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

/// Why the last [sayHello] failed (for troubleshooting).
String lastHelloError = '';

/// Asks host:port who it is. Returns null unless it proves it knows [key] (and, if given, has id [pcId]).
/// Phone Wi-Fi often drops or delays a single request (especially just after waking up), so it tries a few times
/// with longer waits before giving up.
Future<Hello?> sayHello(
  String host,
  int port,
  String key, {
  String pcId = '',
  Duration timeout = const Duration(seconds: 3),
}) async {
  for (final wait in [timeout, timeout * 1.7, timeout * 2.7]) {
    final h = await _helloOnce(host, port, key, pcId, wait);
    if (h != null) return h;
    if (lastHelloError == 'wrong key or not ShutterShuttle' || lastHelloError == 'a different PC') return null;
  }
  return null;
}

Future<Hello?> _helloOnce(String host, int port, String key, String pcId, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  lastHelloError = '';
  try {
    final nonce = _nonce();
    final req = await client
        .getUrl(Uri(scheme: 'http', host: host, port: port, path: '/hello', queryParameters: {'nonce': nonce}))
        .timeout(timeout);
    final res = await req.close().timeout(timeout);
    if (res.statusCode != 200) {
      lastHelloError = 'wrong key or not ShutterShuttle';
      return null;
    }
    final j = jsonDecode(await utf8.decodeStream(res).timeout(timeout)) as Map<String, dynamic>;
    final expected = Hmac(sha256, utf8.encode(key)).convert(utf8.encode('shuttershuttle-hello:$nonce')).toString();
    if (j['app'] != 'ShutterShuttle' || j['proof'] != expected) {
      lastHelloError = 'wrong key or not ShutterShuttle';
      return null;
    }
    final id = '${j['id'] ?? ''}';
    if (pcId.isNotEmpty && id.isNotEmpty && id != pcId) {
      lastHelloError = 'a different PC';
      return null;
    }
    return Hello(id, '${j['name'] ?? ''}', '${j['version'] ?? ''}');
  } catch (e) {
    lastHelloError = '$e';
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Looks for the paired PC on this network by its id (it announces itself over Bonjour/mDNS).
Future<List<(String, int)>> browseForPc(String pcId, {Duration wait = const Duration(seconds: 5)}) async {
  final found = <(String, int)>[];
  if (pcId.isEmpty) return found;
  BonsoirDiscovery? discovery;
  try {
    discovery = BonsoirDiscovery(type: serviceType);
    await discovery.initialize();
    final done = Completer<void>();
    final sub = discovery.eventStream!.listen((event) {
      switch (event) {
        case BonsoirDiscoveryServiceFoundEvent():
          if (event.service.attributes['id'] == pcId) event.service.resolve(discovery!.serviceResolver);
        case BonsoirDiscoveryServiceResolvedEvent():
          final s = event.service;
          if (s.attributes['id'] != pcId) break;
          for (final a in s.hostAddresses) {
            if (!a.contains(':')) found.add((a, s.port)); // IPv4 first: it's what the PC listens on
          }
          if (found.isNotEmpty && !done.isCompleted) done.complete();
        default:
          break;
      }
    });
    await discovery.start();
    await done.future.timeout(wait, onTimeout: () {});
    await sub.cancel();
  } catch (_) {
    // No discovery (e.g. not allowed on this network): the saved address and the QR code still work.
  } finally {
    try {
      await discovery?.stop();
    } catch (_) {}
  }
  return found;
}

/// Finds the paired PC: at its last address, or by looking for it on the network. Returns the (maybe updated) pairing.
Future<Pairing> locatePc(Pairing p) async {
  final hello = await sayHello(p.host, p.port, p.key, pcId: p.pcId);
  if (hello != null) return p.copyWith(pcId: hello.id, pcName: hello.name);
  for (final (host, port) in await browseForPc(p.pcId)) {
    final h = await sayHello(host, port, p.key, pcId: p.pcId);
    if (h != null) return p.copyWith(host: host, port: port, pcId: h.id, pcName: h.name);
  }
  // It's there but doesn't know our key any more? (Settings -> New link on the PC.)
  final anyone = await _answersAtAll(p.host, p.port, p.pcId);
  if (anyone) throw PcError('Your PC made a new link. Scan its QR code again.', expired: true);
  throw PcError(
    "Can't find ${p.pcName.isEmpty ? 'your PC' : p.pcName}. Is ShutterShuttle open, on the same Wi-Fi?",
    offline: true,
  );
}

Future<bool> _answersAtAll(String host, int port, String pcId) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    final req = await client.getUrl(
      Uri(scheme: 'http', host: host, port: port, path: '/hello', queryParameters: {'nonce': _nonce()}),
    );
    final res = await req.close().timeout(const Duration(seconds: 3));
    final j = jsonDecode(await utf8.decodeStream(res)) as Map<String, dynamic>;
    return j['app'] == 'ShutterShuttle' && (pcId.isEmpty || j['id'] == pcId);
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

class PcClient {
  PcClient(this.pairing, {required this.deviceId, required this.deviceName}) {
    _http
      ..connectionTimeout = const Duration(seconds: 6)
      ..idleTimeout = const Duration(seconds: 20)
      ..maxConnectionsPerHost = 4;
  }

  final Pairing pairing;
  final String deviceId;
  final String deviceName;
  final HttpClient _http = HttpClient();

  Uri _url(String path, [Map<String, String> extra = const {}]) => Uri(
    scheme: 'http',
    host: pairing.host,
    port: pairing.port,
    path: path,
    queryParameters: {'k': pairing.key, 'dev': deviceId, 'devname': deviceName, ...extra},
  );

  void close() => _http.close(force: true);

  Future<Map<String, dynamic>> _json(HttpClientResponse res) async {
    final body = await utf8.decodeStream(res);
    Map<String, dynamic> j;
    try {
      j = jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      j = {'error': body};
    }
    if (res.statusCode == 403) throw PcError('Your PC made a new link. Scan its QR code again.', expired: true);
    if (res.statusCode >= 400) throw PcError('${j['error'] ?? 'The PC said no (${res.statusCode})'}');
    return j;
  }

  Future<T> _guard<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on PcError {
      rethrow;
    } on SocketException catch (e) {
      throw PcError('Lost the connection to your PC (${e.osError?.message ?? e.message})', offline: true);
    } on HttpException catch (e) {
      throw PcError('Lost the connection to your PC (${e.message})', offline: true);
    } on TimeoutException {
      throw PcError('Your PC stopped answering', offline: true);
    }
  }

  Future<Map<String, dynamic>> _postJson(String path, Object body, [Map<String, String> extra = const {}]) =>
      _guard(() async {
        final data = utf8.encode(jsonEncode(body));
        final req = await _http.postUrl(_url(path, extra));
        req.headers.contentType = ContentType.json;
        req.contentLength = data.length;
        req.add(data);
        return _json(await req.close().timeout(const Duration(seconds: 30)));
      });

  /// Does the PC already have this file (same name and size)?
  Future<bool> has(String name, int size) async {
    final j = await _postJson('/check', {
      'files': [
        {'name': name, 'size': size},
      ],
    });
    return (j['have'] as List).isNotEmpty;
  }

  /// Sends one file. Returns "saved" or "duplicate". If nothing moves for [stallAfter] the upload is dropped and
  /// reported as a lost connection, so the backup can reconnect and try again instead of hanging forever.
  Future<String> upload(
    File file,
    String name,
    int size,
    DateTime taken, {
    void Function(int sent)? onProgress,
    Duration stallAfter = const Duration(seconds: 45),
  }) => _guard(() async {
    final req = await _http.postUrl(_url('/upload', {'name': name, 'mtime': '${taken.millisecondsSinceEpoch}'}));
    req.headers.contentType = ContentType.binary;
    req.contentLength = size;
    var sent = 0;
    var lastMove = DateTime.now();
    final stalled = PcError('Your PC stopped answering', offline: true);
    final watchdog = Timer.periodic(const Duration(seconds: 5), (_) {
      if (DateTime.now().difference(lastMove) > stallAfter) req.abort(stalled);
    });
    try {
      await req.addStream(
        file.openRead().map((chunk) {
          sent += chunk.length;
          lastMove = DateTime.now();
          onProgress?.call(sent);
          return chunk;
        }),
      );
      lastMove = DateTime.now(); // the PC now writes the file to disk: give it time to answer
      final j = await _json(await req.close().timeout(const Duration(minutes: 5)));
      return '${j['status'] ?? 'saved'}';
    } finally {
      watchdog.cancel();
    }
  });

  Future<List<OutItem>> outbox() => _guard(() async {
    final req = await _http.getUrl(_url('/outbox'));
    final j = await _json(await req.close().timeout(const Duration(seconds: 15)));
    return [for (final i in j['items'] as List) OutItem.fromJson(i as Map<String, dynamic>)];
  });

  /// Downloads a file the PC shared into [dir].
  Future<File> download(OutItem item, Directory dir, {void Function(int got)? onProgress}) => _guard(() async {
    final req = await _http.getUrl(_url('/get/${item.id}', {'dl': '1'}));
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      await _json(res);
      throw PcError('Not shared any more');
    }
    final safe = item.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final out = File('${dir.path}/$safe');
    final sink = out.openWrite();
    var got = 0;
    await for (final chunk in res) {
      sink.add(chunk);
      got += chunk.length;
      onProgress?.call(got);
    }
    await sink.close();
    return out;
  });

  /// Tell the PC these shared files were saved on the phone (it shows "sent to phone").
  Future<void> saved(List<String> ids) async => _postJson('/saved', {'ids': ids});

  Future<void> sendText(String text) async => _postJson('/text', {'text': text});
}

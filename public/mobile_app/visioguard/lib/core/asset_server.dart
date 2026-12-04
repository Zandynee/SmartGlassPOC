// Tiny loopback HTTP server that serves the bundled assets/head/* files
// (index.html, model-viewer.min.js, Draco decoder, head.glb) to the WebView.
//
// Why a server: a WebView cannot fetch the .glb / .wasm from Flutter's asset
// bundle over file:// (CORS), and ES-module scripts need a proper MIME type.
// Bound to 127.0.0.1 only. Needs the INTERNET permission (any socket does) and
// cleartext HTTP to localhost (android:usesCleartextTraffic="true").

import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

class LocalAssetServer {
  LocalAssetServer._();
  static final instance = LocalAssetServer._();

  static const _root = 'assets/head';

  Future<int>? _starting;

  /// Starts the server once and returns its port.
  Future<int> start() => _starting ??= _bind();

  Future<int> _bind() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle);
    return server.port;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      var path = Uri.decodeComponent(req.uri.path);
      if (path == '/') path = '/index.html';
      if (path.contains('..')) {
        res.statusCode = HttpStatus.forbidden;
      } else {
        final data = await rootBundle.load('$_root$path');
        res.headers.contentType = _typeOf(path);
        res.headers.set('Cache-Control', 'no-cache');
        res.contentLength = data.lengthInBytes;
        res.add(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      }
    } catch (_) {
      res.statusCode = HttpStatus.notFound; // e.g. head.glb not added yet
    }
    await res.close();
  }

  ContentType _typeOf(String path) {
    if (path.endsWith('.html')) return ContentType('text', 'html', charset: 'utf-8');
    if (path.endsWith('.js')) return ContentType('text', 'javascript', charset: 'utf-8');
    if (path.endsWith('.wasm')) return ContentType('application', 'wasm');
    if (path.endsWith('.glb')) return ContentType('model', 'gltf-binary');
    return ContentType.binary;
  }
}

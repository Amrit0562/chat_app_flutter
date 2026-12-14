import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

http.Client createAuthClient() {
  final ioClient = HttpClient();
  ioClient.findProxy = (_) => 'DIRECT';
  ioClient.connectionFactory = (uri, _, _) {
    // This server presents the chat.baakhapaa.com certificate only when the
    // client offers an ALPN protocol. The default client offers none and
    // receives the app.baakhapaa.com certificate instead.
    return SecureSocket.startConnect(
      uri.host,
      uri.port,
      supportedProtocols: const ['http/1.1'],
    );
  };
  return IOClient(ioClient);
}

part of '../main.dart';

class RetrievalFailure implements Exception {
  const RetrievalFailure(this.message);
  final String message;
}

/// Checks the public landing page without downloading files or confirming receipt.
class RetrievalService {
  RetrievalService({
    http.Client Function()? clientFactory,
    this.timeout = const Duration(seconds: 20),
  }) : _clientFactory = clientFactory ?? http.Client.new;
  final http.Client Function() _clientFactory;
  final Duration timeout;

  static Uri transferUri({String code = '', String link = ''}) {
    var value = code.trim();
    if (link.trim().isNotEmpty) {
      final uri = Uri.tryParse(link.trim());
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != UploadService.endpoint.host ||
          uri.port != 443 ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          uri.pathSegments.length != 2 ||
          uri.pathSegments.first != 'transfer') {
        throw const RetrievalFailure('Enter a valid FileForge share link.');
      }
      final linkedCode = uri.pathSegments.last;
      if (value.isNotEmpty && value != linkedCode) {
        throw const RetrievalFailure(
          'The share link and access code do not match.',
        );
      }
      value = linkedCode;
    }
    if (!RegExp(r'^[A-Za-z0-9]{8,64}$').hasMatch(value)) {
      throw const RetrievalFailure(
        'Enter a valid transfer code (8–64 letters or numbers).',
      );
    }
    return Uri.https(UploadService.endpoint.host, '/transfer/$value');
  }

  Future<Uri> resolve({String code = '', String link = ''}) async {
    final uri = transferUri(code: code, link: link);
    final client = _clientFactory();
    try {
      final request = http.Request('GET', uri)..followRedirects = false;
      final response = await (() async {
        return http.Response.fromStream(await client.send(request));
      })().timeout(timeout);
      switch (response.statusCode) {
        case 200:
          return uri;
        case 404:
          throw const RetrievalFailure(
            'Transfer not found. Check the code; its files may no longer be available.',
          );
        case 410:
          throw const RetrievalFailure(
            'This transfer has expired or is no longer available.',
          );
        default:
          throw const RetrievalFailure(
            'The server could not retrieve this transfer. Please try again.',
          );
      }
    } on RetrievalFailure {
      rethrow;
    } on TimeoutException {
      throw const RetrievalFailure('The request timed out. Please try again.');
    } catch (_) {
      throw const RetrievalFailure(
        'Could not check the transfer. Check your connection and try again.',
      );
    } finally {
      client.close();
    }
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../config.dart';

/// Resolves a backend-relative media path (e.g. "/media/videos/x.mp4") to an
/// absolute URL. Mirrors admin/src/utils/media.ts.
String mediaUrl(String? path) {
  if (path == null || path.isEmpty) return '';
  if (RegExp(r'^https?://').hasMatch(path)) return path;
  return '${AppConfig.apiOrigin}$path';
}

final _decoded = <String, Uint8List>{};

/// Image for a profile photo. Photos are stored in the profile itself as a
/// small `data:image/jpeg;base64,...` URL (Firebase Storage needs the paid
/// plan); older or admin-set photos may still be ordinary web links.
ImageProvider avatarImage(String url) {
  if (url.startsWith('data:')) {
    // Decode once per photo, so rebuilding a screen doesn't reload it.
    final bytes = _decoded.putIfAbsent(
      url,
      () => base64Decode(url.substring(url.indexOf(',') + 1)),
    );
    return MemoryImage(bytes);
  }
  return NetworkImage(mediaUrl(url));
}

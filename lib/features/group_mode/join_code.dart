import 'dart:convert';

/// Alphabet of characters a Crowd join code may contain.
/// Excludes `0`/`O` and `1`/`I`/`L` to avoid misreading across screens.
const String joinCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/// Strict 6-character code validator matching [joinCodeAlphabet]
/// (excludes `0`, `O`, `1`, `I`, and `L`).
final RegExp joinCodeRegex = RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$');

final RegExp _controlCharRegex = RegExp(r'[\x00-\x1F\x7F]');

/// Removes whitespace and hyphens and uppercases [raw] for join-code matching.
String normalizeJoinCode(String raw) =>
    raw.replaceAll(RegExp(r'[\s-]+'), '').toUpperCase();

/// Returns true iff [raw], once normalized, matches [joinCodeRegex].
bool isValidJoinCode(String raw) =>
    joinCodeRegex.hasMatch(normalizeJoinCode(raw));

bool _hasAllowedCrowdHost(Uri uri) {
  if (uri.hasScheme) {
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    if (scheme == 'crowd' && host == 'join') return true;
    return scheme == 'https' &&
        (host == 'crowdapp.live' || host == 'www.crowdapp.live');
  }
  return !uri.hasAuthority;
}

List<String> _nonEmptySegments(Uri uri) =>
    uri.pathSegments.where((s) => s.isNotEmpty).toList(growable: false);

/// Parses `https://crowdapp.live/join/{CODE}`, `https://www.crowdapp.live/join/{CODE}`,
/// `crowd://join/{CODE}`, or a scheme-less relative `/join/{CODE}` route into a
/// normalized 6-char code.
/// Returns `null` for invalid schemes, hosts, paths, traversal, or malformed codes.
String? parseCrowdJoinUri(Uri uri) {
  if (!_hasAllowedCrowdHost(uri)) return null;
  if (uri.path.contains('..')) return null;
  final segments = _nonEmptySegments(uri);
  if (segments.any((s) => s == '.' || s == '..')) return null;
  if (uri.scheme.toLowerCase() == 'crowd' &&
      uri.host.toLowerCase() == 'join') {
    if (segments.length != 1) return null;
    final code = normalizeJoinCode(segments[0]);
    return isValidJoinCode(code) ? code : null;
  }
  if (segments.length != 2 || segments[0].toLowerCase() != 'join') {
    return null;
  }
  final code = normalizeJoinCode(segments[1]);
  return isValidJoinCode(code) ? code : null;
}

/// Direct app deep link shared via OS Share Sheet (`crowd://join/{CODE}`).
String buildCrowdDeepLink(String code) => 'crowd://join/$code';

/// Decoded Crowd QR join payload: always carries a validated 6-char [code] and,
/// when present in an offline-hotspot QR fragment, validated hotspot fields.
class CrowdJoinPayload {
  const CrowdJoinPayload({
    required this.code,
    this.hotspotSsid,
    this.hotspotPassphrase,
  });

  final String code;
  final String? hotspotSsid;
  final String? hotspotPassphrase;

  bool get hasHotspot => hotspotSsid != null && hotspotSsid!.isNotEmpty;
}

bool _isValidHotspotPair(String? ssid, String passphrase) {
  if (ssid == null || ssid.isEmpty) return false;
  if (_controlCharRegex.hasMatch(ssid) || _controlCharRegex.hasMatch(passphrase)) {
    return false;
  }
  final ssidBytes = utf8.encode(ssid).length;
  if (ssidBytes < 1 || ssidBytes > 32) return false;
  if (passphrase.isNotEmpty) {
    final passBytes = utf8.encode(passphrase).length;
    if (passBytes < 8 || passBytes > 63) return false;
  }
  return true;
}

/// Parses an in-app QR join [uri] including optional offline-hotspot fragment
/// (`#s=<ssid>&p=<passphrase>`). Fragments are stripped by HTTP clients so
/// local credentials are never sent over HTTP.
///
/// Malformed or out-of-bounds fragment parameters are safely discarded while
/// preserving a valid [CrowdJoinPayload.code].
CrowdJoinPayload? parseCrowdJoinPayload(
  Uri uri, {
  bool allowHotspotFragment = true,
}) {
  final code = parseCrowdJoinUri(uri);
  if (code == null) return null;

  if (!allowHotspotFragment || uri.fragment.isEmpty) {
    return CrowdJoinPayload(code: code);
  }

  try {
    final params = Uri.splitQueryString(uri.fragment);
    final ssid = params['s'];
    final passphrase = params['p'] ?? '';
    if (!_isValidHotspotPair(ssid, passphrase)) {
      return CrowdJoinPayload(code: code);
    }
    return CrowdJoinPayload(
      code: code,
      hotspotSsid: ssid,
      hotspotPassphrase: passphrase,
    );
  } catch (_) {
    return CrowdJoinPayload(code: code);
  }
}

/// Builds the QR invite URL, appending `#s=...&p=...` only when both
/// [hotspotSsid] and [hotspotPassphrase] pass IEEE 802.11 / WPA2 bounds.
String buildCrowdJoinQrUrl({
  required String code,
  String? hotspotSsid,
  String? hotspotPassphrase,
}) {
  final base = 'https://crowdapp.live/join/$code';
  final ssid = hotspotSsid;
  final pass = hotspotPassphrase ?? '';
  if (!_isValidHotspotPair(ssid, pass)) return base;
  return '$base#s=${Uri.encodeQueryComponent(ssid!)}'
      '&p=${Uri.encodeQueryComponent(pass)}';
}

/// Returns true when [uri] points to the Crowd `/join` route (valid host or
/// scheme-less relative path with first segment `join`), so malformed join
/// links can be routed explicitly to an error screen instead of Home.
bool isCrowdJoinPath(Uri uri) {
  if (!_hasAllowedCrowdHost(uri)) return false;
  if (uri.scheme.toLowerCase() == 'crowd' &&
      uri.host.toLowerCase() == 'join') {
    return true;
  }
  final segments = _nonEmptySegments(uri);
  return segments.isNotEmpty && segments[0].toLowerCase() == 'join';
}

/// Alphabet of characters a Crowd join code may contain.
/// Excludes `0`/`O` and `1`/`I`/`L` to avoid misreading across screens.
const String joinCodeAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/// Strict 6-character code validator matching [joinCodeAlphabet]
/// (excludes `0`, `O`, `1`, `I`, and `L`).
final RegExp joinCodeRegex = RegExp(r'^[A-HJ-KM-NP-Z2-9]{6}$');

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
    return scheme == 'https' &&
        (host == 'crowdapp.live' || host == 'www.crowdapp.live');
  }
  return !uri.hasAuthority;
}

List<String> _nonEmptySegments(Uri uri) =>
    uri.pathSegments.where((s) => s.isNotEmpty).toList(growable: false);

/// Parses `https://crowdapp.live/join/{CODE}`, `https://www.crowdapp.live/join/{CODE}`,
/// or a scheme-less relative `/join/{CODE}` route into a normalized 6-char code.
/// Returns `null` for invalid schemes, hosts, paths, traversal, or malformed codes.
String? parseCrowdJoinUri(Uri uri) {
  if (!_hasAllowedCrowdHost(uri)) return null;
  if (uri.path.contains('..')) return null;
  final segments = _nonEmptySegments(uri);
  if (segments.any((s) => s == '.' || s == '..')) return null;
  if (segments.length != 2 || segments[0].toLowerCase() != 'join') {
    return null;
  }
  final code = normalizeJoinCode(segments[1]);
  return isValidJoinCode(code) ? code : null;
}

/// Returns true when [uri] points to the Crowd `/join` route (valid host or
/// scheme-less relative path with first segment `join`), so malformed join
/// links can be routed explicitly to an error screen instead of Home.
bool isCrowdJoinPath(Uri uri) {
  if (!_hasAllowedCrowdHost(uri)) return false;
  final segments = _nonEmptySegments(uri);
  return segments.isNotEmpty && segments[0].toLowerCase() == 'join';
}

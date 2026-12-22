import '../../common/models.dart';
import '../group_mode/discovered_room.dart';

/// Pretend shows for looking at Home's nearby card, the list page and the
/// pages behind them without a second phone (issue-nearby-list).
///
/// OFF unless the build says `--dart-define=DEMO_SHOWS=true`. A normal build
/// (store, tag, CI) never contains them: [enabled] is a compile-time constant,
/// so with the default `false` the whole branch is dead code. The room ids all
/// start with [idPrefix] so a demo room can never be mistaken for, or joined as,
/// a real one.
class DemoShows {
  DemoShows._();

  static const bool enabled = bool.fromEnvironment('DEMO_SHOWS');

  static const String idPrefix = 'DEMO_';

  static bool isDemo(DiscoveredRoom room) => room.roomId.startsWith(idPrefix);

  /// Four rooms, stable ids and order so the list does not reshuffle.
  /// [phones] feeds the `members` beacon field read by `phonesIn`.
  static List<DiscoveredRoom> rooms({required DateTime now}) {
    DiscoveredRoom room(
      String id,
      String name,
      int phones, {
      required String avatar,
      required ColorPalette palette,
    }) {
      return DiscoveredRoom(
        roomId: '$idPrefix$id',
        name: name,
        hostAddress: '0.0.0.0',
        port: 0,
        isLocked: false,
        isListable: true,
        lastSeen: now,
        txtData: {
          'members': '$phones',
          'avatar': avatar,
          'pal': '${palette.index}',
        },
      );
    }

    return [
      room(
        'A1',
        'Rooftop Party',
        42,
        avatar: '3fa9c1',
        palette: ColorPalette.coral,
      ),
      room(
        'B2',
        'Club Aurora',
        128,
        avatar: '9b2e57',
        palette: ColorPalette.opulence,
      ),
      room(
        'C3',
        'Birthday Ana',
        7,
        avatar: 'c4d018',
        palette: ColorPalette.tenderness,
      ),
      room(
        'D4',
        'City Festival',
        560,
        avatar: '5e77a3',
        palette: ColorPalette.nature,
      ),
    ];
  }

  /// [real] with the demo rooms appended when the build allows it.
  static List<DiscoveredRoom> merge(
    List<DiscoveredRoom> real, {
    required DateTime now,
  }) {
    if (!enabled) return real;
    return [...real, ...rooms(now: now)];
  }
}

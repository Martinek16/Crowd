import 'package:crowd/common/app_state.dart';
import 'package:crowd/common/models.dart';
import 'package:crowd/features/group_mode/discovered_room.dart';
import 'package:crowd/features/group_mode/group_controller.dart';
import 'package:crowd/features/home/widgets/home_palette.dart';
import 'package:crowd/features/home/widgets/show_look.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

DiscoveredRoom _room(Map<String, String> txt, {String name = 'A', String host = 'ip'}) =>
    DiscoveredRoom(
      roomId: 'room_A',
      name: name,
      hostAddress: host,
      port: 4444,
      isLocked: false,
      isListable: true,
      lastSeen: DateTime(2026),
      txtData: txt,
    );

void main() {
  final own = AppStateNotifier.defaultSettings;

  test('an older announcement never overwrites a newer one', () {
    final fresh = _room({'v': '200', 'pal': '1'}, name: 'New name');
    final stale = _room({'v': '100', 'pal': '2'}, name: 'Old', host: 'nan');
    final merged = GroupController.newestAnnouncement(fresh, stale);
    expect(merged.name, 'New name');
    expect(merged.txtData['pal'], '1');
    expect(merged.hostAddress, 'nan');
    expect(GroupController.newestAnnouncement(stale, fresh).name, 'New name');
  });

  test('hosts that send no revision keep "latest wins"', () {
    final next = _room(const {}, name: 'B');
    expect(GroupController.newestAnnouncement(_room(const {}), next), next);
  });

  test('a card follows the announced palette, custom colours included', () {
    final coral = ShowLook.of(
      _room({'pal': '${ColorPalette.coral.index}'}),
      own,
    );
    expect(coral.photoPalette, ColorPalette.coral);
    final custom = ShowLook.of(
      _room({'pal': '${ColorPalette.custom.index}', 'cc': '00FF00FF00FF'}),
      own,
    );
    final expected = HomePalette.of(const [
      Color(0xFF00FF00),
      Color(0xFFFF00FF),
    ]);
    expect(custom.palette.start, expected.start);
    expect(custom.palette.secondary, expected.secondary);
  });

  test('junk or missing colours fall back to the guest\'s own', () {
    final fallback = ShowLook.of(null, own).palette.start;
    for (final txt in [
      <String, String>{},
      {'pal': '999'},
      {'pal': 'x'},
      {'pal': '${ColorPalette.custom.index}', 'cc': 'zz'},
    ]) {
      expect(ShowLook.of(_room(txt), own).palette.start, fallback);
    }
  });
}

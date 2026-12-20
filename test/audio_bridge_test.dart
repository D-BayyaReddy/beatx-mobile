import 'package:app/audio_bridge.dart';
import 'package:app/audio_handler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'audio_handler_test.dart' show FakePlayer;

void main() {
  for (final action in ['pause', 'stop']) {
    test(
      'JSON $action prevents playback after a delayed source load',
      () async {
        final player = FakePlayer();
        addTearDown(player.events.close);
        final handler = MyAudioHandler(player: player);
        final pending = dispatchAudioMessage(
          '{"action":"play","url":"https://example.com/song","title":"Song"}',
          handler,
        );
        expect(player.loads, hasLength(1));
        expect(handler.mediaItem.value?.title, 'Song');
        await dispatchAudioMessage('{"action":"$action"}', handler);
        player.loads.single.complete(const Duration(seconds: 30));
        await pending;
        expect(player.plays, 0);
        expect(action == 'pause' ? player.pauses : player.stops, 1);
      },
    );
  }
  test(
    'JSON resume restores intent while the source is still loading',
    () async {
      final player = FakePlayer();
      addTearDown(player.events.close);
      final handler = MyAudioHandler(player: player);
      final pending = dispatchAudioMessage(
        '{"action":"play","url":"https://example.com/song"}',
        handler,
      );
      await dispatchAudioMessage('{"action":"pause"}', handler);
      await dispatchAudioMessage('{"action":"resume"}', handler);
      expect(player.plays, 0);
      player.loads.single.complete(null);
      await pending;
      expect(player.plays, 1);
    },
  );
  test('malformed JSON fails without starting a source', () async {
    final player = FakePlayer();
    addTearDown(player.events.close);
    await expectLater(
      dispatchAudioMessage('{', MyAudioHandler(player: player)),
      throwsFormatException,
    );
    expect(player.loads, isEmpty);
    expect(player.plays, 0);
  });
}

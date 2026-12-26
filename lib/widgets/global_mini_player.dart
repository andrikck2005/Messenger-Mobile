import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import '../core/messenger_audio.dart';

class GlobalMiniPlayer extends StatelessWidget {
  const GlobalMiniPlayer({super.key});

  String _format(Duration value) =>
      '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final audio = MessengerAudio.instance;
    if (audio == null) return const SizedBox.shrink();

    return StreamBuilder<MediaItem?>(
      stream: audio.mediaItem,
      initialData: audio.mediaItem.value,
      builder: (context, mediaSnapshot) {
        final item = mediaSnapshot.data;
        if (item == null) return const SizedBox.shrink();
        return StreamBuilder<PlaybackState>(
          stream: audio.playbackState,
          initialData: audio.playbackState.value,
          builder: (context, stateSnapshot) {
            final playing = stateSnapshot.data?.playing ?? false;
            final position = audio.player.position;
            final duration = item.duration ?? audio.player.duration ?? Duration.zero;
            final maxMs = duration.inMilliseconds > 0
                ? duration.inMilliseconds.toDouble()
                : 1.0;
            final currentMs = position.inMilliseconds
                .clamp(0, maxMs.toInt())
                .toDouble();

            return Material(
              color: Theme.of(context).colorScheme.surface,
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 3, 6, 3),
                child: Row(
                  children: [
                    Icon(
                      item.artist == 'Музыка'
                          ? Icons.music_note_rounded
                          : Icons.graphic_eq_rounded,
                      size: 19,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(
                            height: 22,
                            child: StreamBuilder<Duration>(
                              stream: audio.player.positionStream,
                              initialData: position,
                              builder: (context, snapshot) {
                                final value = snapshot.data ?? Duration.zero;
                                final sliderValue = value.inMilliseconds
                                    .clamp(0, maxMs.toInt())
                                    .toDouble();
                                return SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 5,
                                    ),
                                    overlayShape: const RoundSliderOverlayShape(
                                      overlayRadius: 10,
                                    ),
                                    trackShape: const RoundedRectSliderTrackShape(),
                                  ),
                                  child: Slider(
                                    min: 0,
                                    max: maxMs,
                                    value: sliderValue,
                                    onChanged: duration.inMilliseconds <= 0
                                        ? null
                                        : (next) => audio.seek(
                                              Duration(milliseconds: next.round()),
                                            ),
                                  ),
                                );
                              },
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _format(position),
                                style: TextStyle(
                                  fontSize: 9,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                              Text(
                                _format(duration),
                                style: TextStyle(
                                  fontSize: 9,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: playing ? 'Пауза' : 'Продолжить',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                      padding: EdgeInsets.zero,
                      onPressed: playing ? audio.pause : audio.play,
                      icon: Icon(
                        playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        size: 21,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Закрыть плеер',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(width: 30, height: 34),
                      padding: EdgeInsets.zero,
                      onPressed: audio.stop,
                      icon: const Icon(Icons.close_rounded, size: 17),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

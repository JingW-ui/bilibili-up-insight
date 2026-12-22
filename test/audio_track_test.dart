import 'package:bili_benchmark/features/subtitle/domain/audio_track.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AudioTrack.fromPlayUrlData', () {
    test('挑选码率最高的 mp4a 音轨并汇总主备 CDN', () {
      final AudioTrack? track = AudioTrack.fromPlayUrlData(<String, dynamic>{
        'dash': <String, dynamic>{
          'audio': <dynamic>[
            <String, dynamic>{
              'id': 30216,
              'bandwidth': 67000,
              'codecs': 'mp4a.40.2',
              'mimeType': 'audio/mp4',
              'baseUrl': 'https://low.example/a.m4s',
            },
            <String, dynamic>{
              'id': 30280,
              'bandwidth': 203786,
              'codecs': 'mp4a.40.2',
              'mimeType': 'audio/mp4',
              'base_url': '//high.example/a.m4s',
              'backup_url': <dynamic>[
                'https://backup1.example/a.m4s',
                'https://high.example/a.m4s',
                'http://backup2.example/a.m4s',
              ],
            },
          ],
        },
      });

      expect(track, isNotNull);
      expect(track!.id, 30280);
      expect(track.bandwidth, 203786);
      expect(track.candidateUrls, <String>[
        'https://high.example/a.m4s',
        'https://backup1.example/a.m4s',
        'https://backup2.example/a.m4s',
      ]);
      expect(track.host, 'high.example');
    });

    test('也支持直接传入完整响应体，并忽略没有地址的音轨', () {
      final AudioTrack? track = AudioTrack.fromPlayUrlData(<String, dynamic>{
        'data': <String, dynamic>{
          'dash': <String, dynamic>{
            'audio': <dynamic>[
              <String, dynamic>{'id': 30280, 'bandwidth': 999999},
              <String, dynamic>{
                'id': 30280,
                'bandwidth': 192000,
                'codecs': 'mp4a.40.2',
                'baseUrl': 'https://cdn.example/audio.m4s',
              },
            ],
          },
        },
      });
      expect(track?.candidateUrls, <String>['https://cdn.example/audio.m4s']);
    });

    test('没有 dash 音频轨时返回 null', () {
      expect(
        AudioTrack.fromPlayUrlData(<String, dynamic>{
          'dash': <String, dynamic>{'video': <dynamic>[]},
        }),
        isNull,
      );
      expect(AudioTrack.fromPlayUrlData(<String, dynamic>{}), isNull);
    });
  });
}

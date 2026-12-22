import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/network/relay_client.dart';

class UpStat {
  const UpStat({required this.view, required this.likes});

  final int view;
  final int likes;
}

class UpStatRepository {
  const UpStatRepository(this._client);

  final RelayClient _client;

  /// B 站 x/space/upstat 需要登录 Cookie；匿名请求会返回空 data。
  Future<UpStat?> fetch(String mid) async {
    try {
      final Map<String, dynamic> body = await _client.getRaw(
        'api',
        'x/space/upstat',
        query: <String, dynamic>{'mid': mid},
        auth: true,
        timeout: const Duration(seconds: 8),
      );
      final int code = (body['code'] as num?)?.toInt() ?? -1;
      if (code != 0) return null;
      final Map<String, dynamic> data = body['data'] is Map
          ? Map<String, dynamic>.from(body['data'] as Map)
          : const <String, dynamic>{};
      if (data.isEmpty) return null;
      final Map<String, dynamic> archive = data['archive'] is Map
          ? Map<String, dynamic>.from(data['archive'] as Map)
          : const <String, dynamic>{};
      final int? view = (archive['view'] as num?)?.toInt();
      final int? likes = (data['likes'] as num?)?.toInt();
      if (view == null && likes == null) return null;
      return UpStat(view: view ?? 0, likes: likes ?? 0);
    } catch (_) {
      return null;
    }
  }
}

final upStatRepositoryProvider = Provider<UpStatRepository>(
  (Ref ref) => UpStatRepository(ref.watch(relayClientProvider)),
);

/// 仅登录后请求，未登录直接返回 null，避免无效网络请求与限流。
final upStatProvider = FutureProvider.family<UpStat?, String>((
  Ref ref,
  String mid,
) async {
  final AuthState auth = ref.watch(authProvider);
  if (!auth.isLoggedIn) return null;
  return ref.watch(upStatRepositoryProvider).fetch(mid);
});

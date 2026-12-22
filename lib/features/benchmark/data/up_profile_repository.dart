import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/relay_client.dart';
import '../domain/up_profile.dart';

class UpProfileRepository {
  const UpProfileRepository(this._client);

  final RelayClient _client;

  Future<UpProfile> fetch(String mid) async {
    final Map<String, dynamic> data = await _client.getApi(
      'x/web-interface/card',
      query: <String, dynamic>{'mid': mid},
    );
    return UpProfile.fromCardApi(mid, data);
  }
}

final upProfileRepositoryProvider = Provider<UpProfileRepository>(
  (Ref ref) => UpProfileRepository(ref.watch(relayClientProvider)),
);

final upProfileProvider = FutureProvider.family<UpProfile, String>(
  (Ref ref, String mid) => ref.watch(upProfileRepositoryProvider).fetch(mid),
);

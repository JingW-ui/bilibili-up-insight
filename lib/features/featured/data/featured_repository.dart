import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/featured_up.dart';

class FeaturedRepository {
  const FeaturedRepository();

  Future<FeaturedSnapshot> load() async {
    final String raw = await rootBundle.loadString('assets/data/featured.json');
    final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
    return FeaturedSnapshot.fromJson(json);
  }
}

final featuredRepositoryProvider = Provider<FeaturedRepository>(
  (Ref ref) => const FeaturedRepository(),
);

final featuredSnapshotProvider = FutureProvider<FeaturedSnapshot>(
  (Ref ref) => ref.watch(featuredRepositoryProvider).load(),
);

/// 当前选中的分区 / 矩阵筛选，'全部' 表示不筛选。
class FeaturedFilterNotifier extends Notifier<String> {
  @override
  String build() => '全部';

  void select(String tag) => state = tag;
}

final featuredFilterProvider = NotifierProvider<FeaturedFilterNotifier, String>(
  FeaturedFilterNotifier.new,
);

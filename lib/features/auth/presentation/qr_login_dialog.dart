import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/network/relay_client.dart';
import '../../../core/theme/app_colors.dart';

Future<bool> showQrLoginDialog(BuildContext context) async {
  final bool? ok = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext context) => const _QrLoginDialog(),
  );
  return ok == true;
}

class _QrLoginDialog extends ConsumerStatefulWidget {
  const _QrLoginDialog();

  @override
  ConsumerState<_QrLoginDialog> createState() => _QrLoginDialogState();
}

class _QrLoginDialogState extends ConsumerState<_QrLoginDialog> {
  Timer? _timer;
  RelayClient? _client;
  String _qrUrl = '';
  String _qrKey = '';
  String _status = '正在获取二维码…';
  bool _loading = true;
  bool _expired = false;
  bool _polling = false;
  bool _verifying = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _generate());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _generate() async {
    _timer?.cancel();
    setState(() {
      _loading = true;
      _expired = false;
      _status = '正在获取二维码…';
      _qrUrl = '';
      _qrKey = '';
    });
    try {
      final RelayClient client = ref.read(relayClientProvider);
      _client = client;
      final Map<String, dynamic> body = await client.getRaw(
        'passport',
        'x/passport-login/web/qrcode/generate',
        auth: false,
      );
      final Map<String, dynamic>? data = body['data'] is Map
          ? Map<String, dynamic>.from(body['data'] as Map)
          : null;
      if (!mounted) return;
      if (body['code'] != 0 || data == null || '${data['url'] ?? ''}'.isEmpty) {
        setState(() {
          _loading = false;
          _expired = true;
          _status = '二维码获取失败，请点击刷新';
        });
        return;
      }
      setState(() {
        _loading = false;
        _qrUrl = '${data['url']}';
        _qrKey = '${data['qrcode_key'] ?? ''}';
        _status = '请使用 B 站 App 扫码';
      });
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
      _poll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _expired = true;
        _status = '网络错误：${e is RelayException ? e.message : e}';
      });
    }
  }

  Future<void> _poll() async {
    if (_polling || _verifying || _qrKey.isEmpty || _client == null) return;
    _polling = true;
    try {
      final Map<String, dynamic> body = await _client!.getRaw(
        'passport',
        'x/passport-login/web/qrcode/poll',
        query: <String, dynamic>{'qrcode_key': _qrKey},
        auth: false,
      );
      if (!mounted) return;
      final Map<String, dynamic> data = body['data'] is Map
          ? Map<String, dynamic>.from(body['data'] as Map)
          : <String, dynamic>{};
      final int st =
          (data['code'] as num?)?.toInt() ??
          (body['code'] as num?)?.toInt() ??
          -1;
      if (st == 0) {
        _timer?.cancel();
        await _handleSuccess(body, data);
      } else if (st == 86090) {
        if (_status != '已扫码，请在手机上确认') setState(() => _status = '已扫码，请在手机上确认');
      } else if (st == 86038) {
        _timer?.cancel();
        if (!_expired) {
          setState(() {
            _expired = true;
            _status = '二维码已过期，请点击刷新';
          });
        }
      } else if (st == 86101) {
        if (_status != '请使用 B 站 App 扫码') {
          setState(() => _status = '请使用 B 站 App 扫码');
        }
      }
    } catch (_) {
      // 轮询偶发网络抖动：静默跳过，下一轮继续
    } finally {
      _polling = false;
    }
  }

  Future<void> _handleSuccess(
    Map<String, dynamic> body,
    Map<String, dynamic> data,
  ) async {
    _verifying = true;
    String sessdata = '';
    String dede = '';
    final dynamic rawCookies = body['bili_cookies'];
    if (rawCookies is List) {
      for (final dynamic line in rawCookies) {
        final String s = '$line';
        final RegExpMatch? m1 = RegExp(r'(?:^|[\s,])SESSDATA=([^;]+)')
            .firstMatch(s);
        if (m1 != null) sessdata = m1.group(1)!;
        final RegExpMatch? m2 = RegExp(r'(?:^|[\s,])DedeUserID=([^;]+)')
            .firstMatch(s);
        if (m2 != null) dede = m2.group(1)!;
      }
    }
    final dynamic cookieInfo = data['cookie_info'];
    if (sessdata.isEmpty &&
        cookieInfo is Map &&
        cookieInfo['cookies'] is List) {
      for (final dynamic c in cookieInfo['cookies'] as List) {
        if (c is Map && c['name'] == 'SESSDATA') {
          sessdata = '${c['value'] ?? ''}';
        }
        if (c is Map && c['name'] == 'DedeUserID') {
          dede = '${c['value'] ?? ''}';
        }
      }
    }
    if (sessdata.isEmpty && '${data['url'] ?? ''}'.isNotEmpty) {
      final Uri? u = Uri.tryParse('${data['url']}');
      sessdata = u?.queryParameters['SESSDATA'] ?? '';
      dede = u?.queryParameters['DedeUserID'] ?? '';
    }
    if (sessdata.isEmpty) {
      if (mounted) {
        setState(() {
          _verifying = false;
          _expired = true;
          _status = '登录失败：未取到凭证，请刷新重试';
        });
      }
      return;
    }
    if (mounted) setState(() => _status = '登录成功，正在验证…');
    try {
      final String cookie =
          'SESSDATA=$sessdata${dede.isNotEmpty ? '; DedeUserID=$dede' : ''}';
      final Map<String, dynamic> nav = await _client!.getRaw(
        'api',
        'x/web-interface/nav',
        cookieOverride: cookie,
      );
      final Map<String, dynamic> d = nav['data'] is Map
          ? Map<String, dynamic>.from(nav['data'] as Map)
          : <String, dynamic>{};
      if (d['isLogin'] == true && '${d['uname'] ?? ''}'.isNotEmpty) {
        await ref
            .read(authProvider.notifier)
            .save(
              sessdata: sessdata,
              dede: dede,
              uname: '${d['uname']}',
              face: '${d['face'] ?? ''}',
            );
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
    } catch (_) {
      // fallthrough
    }
    if (mounted) {
      setState(() {
        _verifying = false;
        _expired = true;
        _status = '凭证校验失败，请刷新重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 330),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      '扫码登录 B 站',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 22,
                      color: AppColors.tertiary,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Container(
                width: 232,
                height: 232,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.borderSoft),
                ),
                alignment: Alignment.center,
                child: _loading
                    ? const CircularProgressIndicator(strokeWidth: 2.5)
                    : (_qrUrl.isEmpty || _expired)
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const Icon(
                            Icons.qr_code_2_rounded,
                            size: 48,
                            color: AppColors.tertiary,
                          ),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: _generate,
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('刷新二维码'),
                          ),
                        ],
                      )
                    : QrImageView(
                        data: _qrUrl,
                        version: QrVersions.auto,
                        size: 208,
                        backgroundColor: Colors.white,
                        eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: AppColors.ink,
                        ),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: AppColors.ink,
                        ),
                      ),
              ),
              const SizedBox(height: 14),
              Text(
                _status,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '登录后可解锁近 30 天投稿、合集详情与字幕分析。\n凭证仅保存在本机，不会上传服务器。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.tertiary,
                  height: 1.55,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

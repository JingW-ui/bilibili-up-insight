import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/auth/auth_state.dart';
import '../../../core/network/relay_client.dart';
import '../../../core/theme/app_colors.dart';
import '../data/bili_web_login_bridge.dart';

const String _biliLoginUrl =
    'https://passport.bilibili.com/login?gourl=https%3A%2F%2Fwww.bilibili.com%2F';
const String _mobileUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

/// 直接打开 B 站官方登录页；登录完成后读取 Cookie、校验并保存，返回是否登录成功。
Future<bool> showBilibiliLogin(BuildContext context) async {
  final bool? ok = await Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute<bool>(
      fullscreenDialog: true,
      builder: (BuildContext context) => const BilibiliLoginPage(),
    ),
  );
  return ok == true;
}

class BilibiliLoginPage extends ConsumerStatefulWidget {
  const BilibiliLoginPage({super.key});

  @override
  ConsumerState<BilibiliLoginPage> createState() => _BilibiliLoginPageState();
}

class _BilibiliLoginPageState extends ConsumerState<BilibiliLoginPage> {
  WebViewController? _controller;
  Timer? _cookieTimer;
  bool _loadingPage = true;
  bool _verifying = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _openLogin());
  }

  @override
  void dispose() {
    _cookieTimer?.cancel();
    super.dispose();
  }

  Future<void> _openLogin() async {
    if (!mounted) return;
    _cookieTimer?.cancel();
    await BiliWebLoginBridge.clearCookies();
    if (!mounted) return;
    setState(() {
      _loadingPage = true;
      _verifying = false;
      _error = '';
    });

    final WebViewController controller = WebViewController();
    _controller = controller;
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(Colors.white);
    await controller.setUserAgent(_mobileUserAgent);
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => _loadingPage = true);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _loadingPage = false);
        },
        onWebResourceError: (WebResourceError error) {
          if (!mounted || error.isForMainFrame != true) return;
          setState(() {
            _loadingPage = false;
            _error = '授权页加载失败，请检查网络后重试';
          });
        },
      ),
    );
    if (!mounted) return;
    setState(() {});
    await controller.loadRequest(Uri.parse(_biliLoginUrl));
    _cookieTimer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => _checkCookie(),
    );
  }

  Future<void> _checkCookie() async {
    if (!mounted || _verifying || _error.isNotEmpty) return;
    final BiliWebCookie? cookie = await BiliWebLoginBridge.readCookie();
    if (!mounted || cookie == null || _verifying) return;
    _cookieTimer?.cancel();
    await _verifyAndSave(cookie);
  }

  Future<void> _verifyAndSave(BiliWebCookie cookie) async {
    setState(() {
      _verifying = true;
      _error = '';
    });
    try {
      final Map<String, dynamic> nav = await ref
          .read(relayClientProvider)
          .getRaw(
            'api',
            'x/web-interface/nav',
            cookieOverride: cookie.cookieHeader,
          );
      final Map<String, dynamic> data = nav['data'] is Map
          ? Map<String, dynamic>.from(nav['data'] as Map)
          : <String, dynamic>{};
      if (data['isLogin'] == true && '${data['uname'] ?? ''}'.isNotEmpty) {
        final String dede = cookie.dede.isNotEmpty
            ? cookie.dede
            : '${data['mid'] ?? ''}';
        await ref
            .read(authProvider.notifier)
            .save(
              sessdata: cookie.sessdata,
              dede: dede,
              uname: '${data['uname']}',
              face: '${data['face'] ?? ''}',
            );
        await BiliWebLoginBridge.clearCookies();
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      if (mounted) {
        setState(() {
          _verifying = false;
          _error = '登录凭证校验失败，请重新登录';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _verifying = false;
          _error = e is RelayException
              ? '无法校验登录状态：${e.message}'
              : '无法校验登录状态，请检查网络后重试';
        });
      }
    }
  }

  void _reloadLogin() {
    if (_verifying) return;
    _openLogin();
  }

  @override
  Widget build(BuildContext context) {
    final WebViewController? controller = _controller;
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          tooltip: '关闭',
          onPressed: () => Navigator.of(context).pop(false),
          icon: const Icon(Icons.close_rounded, size: 22),
        ),
        title: const Text(
          'B 站授权登录',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新登录页',
            onPressed: _verifying ? null : _reloadLogin,
            icon: const Icon(Icons.refresh_rounded, size: 21),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 7),
            color: AppColors.surfaceSoft,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  Icons.lock_outline_rounded,
                  size: 13,
                  color: AppColors.tertiary,
                ),
                SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'B 站官方登录页 · 登录完成后自动返回，凭证仅保存在本机',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_loadingPage)
            const LinearProgressIndicator(
              minHeight: 2,
              color: AppColors.pink,
              backgroundColor: AppColors.borderSoft,
            ),
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (controller != null)
                  WebViewWidget(controller: controller)
                else
                  const SizedBox.expand(),
                if (_verifying)
                  const ColoredBox(
                    color: Color(0xE6FFFFFF),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: AppColors.pink,
                          ),
                          SizedBox(height: 14),
                          Text(
                            '登录成功，正在验证…',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_error.isNotEmpty && !_verifying)
                  ColoredBox(
                    color: const Color(0xF7FFFFFF),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(
                              Icons.error_outline_rounded,
                              size: 36,
                              color: AppColors.tertiary,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _error,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _reloadLogin,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.pink,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(
                                Icons.refresh_rounded,
                                size: 17,
                              ),
                              label: const Text('重新打开登录页'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
// 中继访问控制的轻量单元测试：`node --test relay/aliyun/`（不依赖任何第三方包）。
const { test } = require('node:test');
const assert = require('node:assert/strict');

process.env.RELAY_NO_LISTEN = '1';
delete process.env.RELAY_APP_KEY;
delete process.env.RELAY_CLIENT_IP_MODE;

const { allowedProxyPath, clientIp, originOk, clientOk } = require('./server.js');

test('api 白名单放行 App 与站点工具实际使用的接口', () => {
  for (const p of [
    'x/web-interface/nav',
    'x/web-interface/view',
    'x/web-interface/wbi/view',
    'x/player/wbi/v2',
    'x/player/playurl',
    'x/space/wbi/arc/search',
    'x/polymer/web-space/seasons_archives_list',
    'x/v2/dm/web/seg.so',
    'x/v3/fav/resource/list',
  ]) {
    assert.equal(allowedProxyPath('api', p), p, p);
  }
});

test('passport 只放行扫码登录相关接口', () => {
  assert.equal(
    allowedProxyPath('passport', 'x/passport-login/web/qrcode/generate'),
    'x/passport-login/web/qrcode/generate'
  );
  assert.equal(
    allowedProxyPath('passport', 'x/passport-login/web/qrcode/poll'),
    'x/passport-login/web/qrcode/poll'
  );
  assert.equal(allowedProxyPath('passport', 'x/passport-login/web/cookie/info'), null);
});

test('未登记接口、路径穿越与编码绕过一律拒绝', () => {
  for (const p of [
    'x/web-interface/search/all/v2',
    'x/member/web/account',
    'x/space/wbi/arc/search/../../other',
    'x/space/wbi/arc/search/',
    '/x/web-interface/nav',
    'x/space/../web-interface/nav',
    'x%2fweb-interface%2f..%2fsecret',
    'x/web-interface/nav?x=1',
    '',
    null,
    undefined,
  ]) {
    assert.equal(allowedProxyPath('api', p), null, String(p));
  }
  // 编码后的白名单路径会被规范化回白名单原值，不会放大访问范围
  assert.equal(
    allowedProxyPath('api', 'x%2fweb-interface%2fnav'),
    'x/web-interface/nav'
  );
  // 解码后不在白名单同样拒绝
  assert.equal(allowedProxyPath('api', 'x%2fmember%2fweb%2faccount'), null);
  // 大小写不一致不命中
  assert.equal(allowedProxyPath('api', 'X/web-interface/nav'), null);
  // api 前缀不能访问 passport 接口，反之亦然
  assert.equal(allowedProxyPath('api', 'x/passport-login/web/qrcode/generate'), null);
});

test('clientIp 默认取 X-Forwarded-For 最右一跳并校验格式', () => {
  const req = {
    headers: { 'x-forwarded-for': '1.2.3.4, 2408:8207::1' },
    socket: { remoteAddress: '10.0.0.1' },
  };
  assert.equal(clientIp(req), '2408:8207::1');

  assert.equal(
    clientIp({ headers: { 'x-forwarded-for': 'not-an-ip, also bad' }, socket: { remoteAddress: '10.0.0.1' } }),
    '10.0.0.1'
  );
  assert.equal(
    clientIp({ headers: {}, socket: { remoteAddress: '10.0.0.1' } }),
    '10.0.0.1'
  );
});

test('Origin 白名单', () => {
  assert.equal(originOk({ headers: { origin: 'https://jingw-ui.github.io' } }), true);
  assert.equal(originOk({ headers: { origin: 'http://localhost:3000' } }), true);
  assert.equal(originOk({ headers: { origin: 'https://evil.example.com' } }), false);
  // 原生 App 不带 Origin
  assert.equal(originOk({ headers: {} }), true);
});

test('未配置 RELAY_APP_KEY 时原生请求放行，浏览器请求总放行', () => {
  assert.equal(clientOk({ headers: {} }), true);
  assert.equal(clientOk({ headers: { origin: 'https://evil.example.com' } }), true);
});
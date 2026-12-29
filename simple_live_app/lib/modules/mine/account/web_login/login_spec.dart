import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/models/db/account.dart';
import 'package:simple_live_core/simple_live_core.dart';

class WebLoginRequest {
  const WebLoginRequest(this.account, {this.qrMode = false});
  final Account account;
  final bool qrMode;
  LoginSpec get spec => LoginSpec.platforms[account.siteId]!;
}

/// Android login targets and site capabilities from xiaoyaocz/simple_live_app
/// (2e8ec2ff, crates/simple_live_sites/src/account/platforms.rs).
class LoginSpec {
  const LoginSpec(this.id, this.url, this.hosts, this.origins, this.fields);
  final String id;
  final String url;
  final List<String> hosts;
  final List<String> origins;
  final List<String> fields;
  bool get isDouyin => id == Constant.kDouyin;
  bool get desktop => id != Constant.kBiliBili;

  static const platforms = {
    Constant.kBiliBili: LoginSpec(Constant.kBiliBili, 'https://passport.bilibili.com/login', [
      'passport.bilibili.com',
      'account.bilibili.com',
      'm.bilibili.com',
      'www.bilibili.com',
      'live.bilibili.com',
      'bilibili.com'
    ], [
      'api.bilibili.com',
      'www.bilibili.com',
      'live.bilibili.com'
    ], [
      'SESSDATA',
      'DedeUserID',
      'buvid3',
      'buvid4',
      'bili_jct'
    ]),
    Constant.kDouyu: LoginSpec(Constant.kDouyu, 'https://passport.douyu.com/member/login', [
      'passport.douyu.com',
      'www.douyu.com',
      'm.douyu.com',
      'douyu.com'
    ], [
      'www.douyu.com',
      'm.douyu.com'
    ], [
      'acf_uid',
      'acf_auth',
      'acf_jwt_token',
      'acf_did',
      'acf_nickname',
      'acf_avatar',
      'dy_did',
      'dy_accounts_main',
      'm_uid',
      'm_did',
      'm_nickname',
      'm_ct',
      'm_ltkid',
      'm_biz',
      'm_stk'
    ]),
    Constant.kHuya: LoginSpec(Constant.kHuya, 'https://i.huya.com/', [
      'i.huya.com',
      'www.huya.com',
      'm.huya.com',
      'udb.huya.com',
      'udblgn.huya.com',
      'udb3lgn.huya.com',
      'aq.huya.com',
      'huya.com'
    ], [
      'www.huya.com',
      'i.huya.com',
      'udb.huya.com'
    ], [
      'yyuid',
      'udb_passdata',
      'udb_biztoken',
      'udb_n',
      'udb_uid',
      'huya_ua',
      'guid',
      '__yamid_tt1',
      '__yamid_new',
      'LBS'
    ]),
    Constant.kDouyin: LoginSpec(Constant.kDouyin, 'https://creator.douyin.com/', [
      'creator.douyin.com',
      'live.douyin.com',
      'www.douyin.com',
      'm.douyin.com',
      'sso.douyin.com',
      'passport.douyin.com',
      'login.douyin.com',
      'douyin.com',
      'verify.snssdk.com',
      'rmc.bytedance.com'
    ], [
      'live.douyin.com',
      'www.douyin.com',
      'douyin.com'
    ], [
      'sessionid',
      'sessionid_ss',
      'ttwid',
      'sid_guard',
      'uid_tt',
      'uid_tt_ss',
      's_v_web_id',
      'csrf_session_id',
      'passport_csrf_token',
      'passport_csrf_token_default',
      'odin_tt',
      'msToken'
    ]),
  };

  bool allows(Uri? uri) =>
      uri != null && uri.scheme == 'https' && uri.port == 443 && uri.userInfo.isEmpty && hosts.contains(uri.host);

  Map<String, Object> get viewOptions => {
        'start': url,
        'hosts': hosts,
        'origins': origins,
        'fields': fields,
        'desktop': desktop,
      };

  // A completed web sign-in still has to be verified by the platform API.
  String? authorization(Map<String, String> response) {
    final values = <String, String>{};
    for (final name in fields) {
      final value = response[name];
      if (value == null || value.isEmpty) continue;
      if (value.length > 4096 || value.contains(RegExp(r'[\x00-\x20;\x7f]'))) return null;
      values[name] = value;
    }
    final header = values.entries.map((e) => '${e.key}=${e.value}').join('; ');
    if (header.isEmpty || header.length > 16384) return null;
    final ready = switch (id) {
      Constant.kBiliBili => values.containsKey('SESSDATA'),
      Constant.kDouyu => DouyuSite.isLoginCookieReady(header),
      Constant.kHuya => HuyaSite.isLoginCookieReady(header),
      Constant.kDouyin => values.containsKey('sessionid') || values.containsKey('sessionid_ss'),
      _ => false,
    };
    return ready ? header : null;
  }
}

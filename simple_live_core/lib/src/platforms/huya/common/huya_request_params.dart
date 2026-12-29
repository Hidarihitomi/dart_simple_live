mixin HuyaRequestParams {
  static const String baseUrl = 'https://www.huya.com';
  static const String kUserAgent = 'Slive/1.8';

  // Public media and interaction requests must never inherit the room's login.
  static Map<String, String> get requestHeaders => {
        'User-Agent': kUserAgent,
        'Referer': '$baseUrl/',
      };
}

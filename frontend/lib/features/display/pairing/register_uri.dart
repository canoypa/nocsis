Uri registerUri(String code) => Uri(
  scheme: Uri.base.scheme,
  host: Uri.base.host,
  port: Uri.base.hasPort ? Uri.base.port : null,
  path: '/display/register',
  queryParameters: {'code': code},
);

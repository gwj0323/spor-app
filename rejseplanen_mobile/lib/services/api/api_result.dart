/// Where the data in an [ApiResult] came from.
enum DataSource {
  /// Fresh from the Rejseplanen API.
  live,

  /// Built-in sample timetable, used only when no API key is set and demo
  /// data is enabled. Never shown in place of a failed live request.
  demo,

  /// The last successful live response for the same request, shown because
  /// the current request failed (see [ApiResult.failure]).
  cache,
}

enum ApiFailureKind {
  /// No accessId configured and demo data is off.
  noApiKey,

  /// HTTP 401/403: the accessId is wrong or revoked.
  invalidKey,

  /// HTTP 429 or a quota error from the API.
  quotaExceeded,

  /// HTTP 400: the API rejected the request (e.g. an unknown stop).
  invalidRequest,

  /// No connection, DNS failure, TLS error, ...
  network,
  timeout,

  /// HTTP 5xx.
  server,

  /// A 200 response that could not be parsed.
  badResponse,

  /// Nearby search from outside Denmark.
  outsideDenmark,
}

class ApiFailure {
  final ApiFailureKind kind;
  final int? statusCode;

  /// API error code/text or exception summary, with the accessId redacted.
  final String? detail;

  const ApiFailure(this.kind, {this.statusCode, this.detail});

  /// i18n key describing this failure to the user.
  String get messageKey => switch (kind) {
        ApiFailureKind.noApiKey => 'api_err_no_key_no_mock',
        ApiFailureKind.invalidKey => 'api_err_invalid_key',
        ApiFailureKind.quotaExceeded => 'api_err_quota',
        ApiFailureKind.invalidRequest => 'api_err_invalid_request',
        ApiFailureKind.network => 'api_err_network',
        ApiFailureKind.timeout => 'api_err_timeout',
        ApiFailureKind.server => 'api_err_server',
        ApiFailureKind.badResponse => 'api_err_bad_response',
        ApiFailureKind.outsideDenmark => 'station_outside_desc',
      };

  /// Whether retrying the same request later can help.
  bool get isTransient =>
      kind == ApiFailureKind.network ||
      kind == ApiFailureKind.timeout ||
      kind == ApiFailureKind.server ||
      kind == ApiFailureKind.quotaExceeded;

  @override
  String toString() => 'ApiFailure($kind, status: $statusCode, detail: $detail)';
}

class ApiException implements Exception {
  final ApiFailure failure;
  const ApiException(this.failure);

  @override
  String toString() => failure.toString();
}

class ApiResult<T> {
  final T data;
  final DataSource source;

  /// Set when the live request failed. [data] is then empty, or a cached
  /// copy when [source] is [DataSource.cache].
  final ApiFailure? failure;

  /// When the cached data was fetched, for [DataSource.cache].
  final DateTime? fetchedAt;

  const ApiResult(this.data, {this.source = DataSource.live, this.failure, this.fetchedAt});

  const ApiResult.failed(this.data, ApiFailure this.failure)
      : source = DataSource.live,
        fetchedAt = null;

  bool get isMock => source == DataSource.demo;
  bool get isCached => source == DataSource.cache;
  bool get hasFailure => failure != null;
}

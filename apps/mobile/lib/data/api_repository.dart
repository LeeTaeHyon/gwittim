import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'last_recommendations.dart';
import 'models.dart';
import 'repository.dart';
import 'shared_notices.dart';

/// 로그인 토큰 공급자 (Firebase Auth ID 토큰). 로그인 전이면 null.
/// [refresh]이면 받아 둔 토큰을 쓰지 않고 새로 받는다.
typedef TokenProvider = Future<String?> Function({bool refresh});

/// 서버 API(backend/api, W13)를 쓰는 실제 Repository.
/// 사용자 ID는 보내지 않는다. 서버가 토큰에서 정한다 (SPEC §5).
class ApiNoticeRepository implements NoticeRepository, SharedNoticeApi, HasLastRecommendations {
  ApiNoticeRepository({
    required this.baseUrl,
    required this.tokenProvider,
    this.lastRecommendations,
    http.Client? client,
    AssetDictionaries? dictionaries,
    this.timeout = const Duration(seconds: 15),
    this.analysisTimeout = const Duration(seconds: 90),
  }) : _client = client ?? http.Client(),
       _dictionaries = dictionaries ?? AssetDictionaries();

  @override
  final LastRecommendations? lastRecommendations;
  int _requestId = 0;
  int _lastSavedId = 0;

  final Uri baseUrl;
  final TokenProvider tokenProvider;
  final Duration timeout;

  /// 상세 분석은 AI가 답할 때까지 30초 안팎 걸린다.
  final Duration analysisTimeout;
  final http.Client _client;
  final AssetDictionaries _dictionaries;

  static const _errorKinds = {
    'unauthenticated': RepositoryErrorKind.unauthenticated,
    'permission_denied': RepositoryErrorKind.permissionDenied,
    'invalid_argument': RepositoryErrorKind.invalidArgument,
    'not_found': RepositoryErrorKind.notFound,
    'unavailable': RepositoryErrorKind.unavailable,
    'insufficient_credits': RepositoryErrorKind.insufficientCredits,
    'request_in_progress': RepositoryErrorKind.requestInProgress,
    'consent_required': RepositoryErrorKind.consentRequired,
    'rate_limited': RepositoryErrorKind.rateLimited,
  };

  Future<http.Response> _send(String method, String path, {Map<String, dynamic>? body, Duration? wait}) async {
    final token = await tokenProvider();
    if (token == null) throw const RepositoryException(RepositoryErrorKind.unauthenticated);
    var response = await _request(method, path, token, body, wait ?? timeout);
    // 기기 시계가 틀리면 만료된 토큰을 아직 쓸 수 있다고 보고 그대로 줄 수 있다.
    // 401이면 토큰을 새로 받아 한 번만 다시 보낸다. 서버는 401일 때 요청을 처리하지 않으므로 저장·삭제도 다시 보내도 된다.
    if (response.statusCode == 401) {
      final fresh = await tokenProvider(refresh: true);
      if (fresh != null && fresh != token) response = await _request(method, path, fresh, body, wait ?? timeout);
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return response;
    throw RepositoryException(_kindOf(response), fromServer: true);
  }

  Future<http.Response> _request(
    String method,
    String path,
    String token,
    Map<String, dynamic>? body,
    Duration wait,
  ) async {
    final request = http.Request(method, baseUrl.resolve(path))
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      // 한도는 응답 머리와 본문 읽기를 합친 전체에 건다(본문이 끝나지 않아도 멈추지 않게)
      return await (() async => http.Response.fromStream(await _client.send(request)))().timeout(wait);
    } on TimeoutException {
      throw const RepositoryException(RepositoryErrorKind.unavailable);
    } on SocketException {
      throw const RepositoryException(RepositoryErrorKind.unavailable);
    } on http.ClientException {
      throw const RepositoryException(RepositoryErrorKind.unavailable);
    }
  }

  RepositoryErrorKind _kindOf(http.Response response) {
    try {
      final code = (jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>)['error']['code'] as String;
      return _errorKinds[code] ?? RepositoryErrorKind.unavailable;
    } catch (_) {
      return switch (response.statusCode) {
        401 => RepositoryErrorKind.unauthenticated,
        403 => RepositoryErrorKind.permissionDenied,
        404 => RepositoryErrorKind.notFound,
        400 => RepositoryErrorKind.invalidArgument,
        402 => RepositoryErrorKind.insufficientCredits,
        409 => RepositoryErrorKind.requestInProgress,
        429 => RepositoryErrorKind.rateLimited,
        _ => RepositoryErrorKind.unavailable,
      };
    }
  }

  Map<String, dynamic> _json(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;

  Future<T?> _orNullIfNotFound<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on RepositoryException catch (e) {
      if (e.kind == RepositoryErrorKind.notFound) return null;
      rethrow;
    }
  }

  /// 공고 1건 판정 요청 제한 (eligibility-anywhere-spec §4.1). 일반 요청 15초와 따로 둔다. 응답 머리와 본문 읽기를 합친 전체에 건다.
  static const eligibilityTimeout = Duration(seconds: 8);

  @override
  Future<Recommendation?> getEligibility(String noticeId) async {
    try {
      return await _orNullIfNotFound(
        () async => Recommendation.fromJson(
          _json(await _send('GET', 'v1/notices/${Uri.encodeComponent(noticeId)}/eligibility', wait: eligibilityTimeout)),
        ),
      );
    } on RepositoryException catch (e) {
      if (e.kind == RepositoryErrorKind.unavailable) return null;
      rethrow;
    }
  }

  /// 서버 최대인 50건을 받는다. 공고 탭·달력·브리핑이 함께 쓴다 (D-026).
  static const recommendationLimit = 50;

  @override
  Future<RecommendationList> listRecommendations() => searchNotices();

  @override
  Future<RecommendationList> searchNotices({String query = '', String? category}) async {
    final path = Uri(
      path: 'v1/recommendations',
      queryParameters: {
        'limit': '$recommendationLimit',
        if (query.trim().isNotEmpty) 'q': query.trim(),
        'category': ?category,
      },
    );
    final id = ++_requestId;
    final body = utf8.decode((await _send('GET', path.toString())).bodyBytes);
    final list = RecommendationList.fromJson(jsonDecode(body) as Map<String, dynamic>);
    // 새로 고침 전에 보낸 요청이 뒤늦게 끝나도 새 저장본을 덮지 않는다.
    if (query.trim().isEmpty && category == null && id > _lastSavedId) {
      _lastSavedId = id;
      unawaited(lastRecommendations?.save(body));
    }
    return list;
  }

  @override
  Future<Notice?> getNotice(String noticeId) => _orNullIfNotFound(
    () async => Notice.fromJson(_json(await _send('GET', 'v1/notices/${Uri.encodeComponent(noticeId)}'))),
  );

  @override
  Future<Map<String, String>> categoryNames() => _dictionaries.categoryNames();

  @override
  Future<List<DictionaryItem>> dictionary(String name) => _dictionaries.load(name);

  @override
  Future<Map<String, List<String>>> majorInterests() => _dictionaries.majorInterests();

  @override
  Future<UserProfile?> getProfile() =>
      _orNullIfNotFound(() async => UserProfile.fromJson(_json(await _send('GET', 'v1/profile'))));

  @override
  Future<void> updateProfile(UserProfile profile) async {
    await _send('PUT', 'v1/profile', body: profile.toJson());
  }

  @override
  Future<void> deleteAccountData() async {
    await _send('DELETE', 'v1/profile');
  }

  @override
  Future<List<SavedEntry>> listSaved() async {
    final data = _json(await _send('GET', 'v1/saved'));
    return [
      for (final i in data['items'] as List)
        SavedEntry(
          saved: SavedNotice.fromJson(i['saved'] as Map<String, dynamic>),
          notice: NoticeSummary.fromJson(i['notice'] as Map<String, dynamic>),
        ),
    ];
  }

  @override
  Future<void> saveNotice(String noticeId) async {
    await _send('PUT', 'v1/saved/${Uri.encodeComponent(noticeId)}');
  }

  @override
  Future<void> deleteSaved(String noticeId) async {
    await _send('DELETE', 'v1/saved/${Uri.encodeComponent(noticeId)}');
  }

  @override
  Future<AnalysisResponse> requestAnalysis({
    required String noticeId,
    required String requestId,
    AnalysisChips chips = const AnalysisChips(),
  }) async {
    final body = {'notice_id': noticeId, 'request_id': requestId, 'chips': chips.toJson()};
    return AnalysisResponse.fromJson(_json(await _send('POST', 'v1/analysis', body: body, wait: analysisTimeout)));
  }

  @override
  Future<ExternalSearchResult> requestExternalSearch({
    required String requestId,
    String? category,
    List<String> interests = const [],
    String? period,
    List<String> regions = const [],
    String query = '',
  }) async {
    var text = query.trim();
    if (text.runes.length > externalQueryMax) text = String.fromCharCodes(text.runes.take(externalQueryMax));
    final body = {
      'request_id': requestId,
      'category': ?category,
      if (interests.isNotEmpty) 'interests': interests,
      'period': ?period,
      if (regions.isNotEmpty) 'regions': regions,
      if (text.isNotEmpty) 'query': text,
    };
    return ExternalSearchResult.fromJson(_json(await _send('POST', 'v1/external-search', body: body, wait: analysisTimeout)));
  }

  @override
  Future<AnalysisResponse?> getAnalysis(String noticeId) => _orNullIfNotFound(
    () async => AnalysisResponse.fromJson(_json(await _send('GET', 'v1/analysis/${Uri.encodeComponent(noticeId)}'))),
  );

  @override
  Future<Credits> getCredits() async => Credits.fromJson(_json(await _send('GET', 'v1/credits')));

  @override
  Future<SubmitSharedResult> submitShared({required String text, required ShareInput input, bool? ocrEdited}) async {
    final body = {
      'text': text,
      'input': input.code,
      'ocr_edited': ?(input == ShareInput.imageOcr ? (ocrEdited ?? false) : null),
      // 학교 밖 찾기 저장(D-095)은 카톡 넘기기 동의 버전을 보내지 않는다
      if (input != ShareInput.webSearch) 'consent_version': shareConsentVersion,
    };
    final json = _json(await _send('POST', 'v1/shared-notices', body: body));
    if (json['stored'] == false) return const SubmitSharedResult(null);
    return SubmitSharedResult(SharedNoticeItem.fromJson(json));
  }

  @override
  Future<List<SharedNoticeItem>> listShared() async {
    final data = _json(await _send('GET', 'v1/shared-notices'));
    return [for (final i in data['items'] as List) SharedNoticeItem.fromJson(i as Map<String, dynamic>)];
  }

  @override
  Future<void> deleteShared(String id) async {
    await _send('DELETE', 'v1/shared-notices/${Uri.encodeComponent(id)}');
  }

  @override
  Future<Credits> demoRefillCredits() async => Credits.fromJson(_json(await _send('POST', 'v1/credits/demo-refill')));
}

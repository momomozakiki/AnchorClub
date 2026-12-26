import 'package:anchorclub_mobile/src/club_api.dart';
import 'package:anchorclub_mobile/src/introductions_api.dart';
import 'package:anchorclub_mobile/src/points_api.dart';

const testCurrencies = <Currency>[
  (code: 'SGD', label: 'Singapore dollar', decimals: 2),
  (code: 'JPY', label: 'Japanese yen', decimals: 0),
];

/// A small in-memory stand-in. The rules themselves are tested on the database.
class FakeIntroductionsApi implements IntroductionsApi {
  final calls = <String>[];
  final keys = <String>[];
  bool canStart = true;
  bool canRecord = true;
  List<Introduction> list = [];
  List<Pair> pairs = [];
  List<Deal> dealList = [];
  Contact own = const Contact(phone: '+65 8111 0009', email: 'me@home.example');

  /// The database doesn't have introductions yet.
  bool missing = false;

  /// The next action is refused with this message, or its answer is lost.
  PointsResult? next;
  Contact? shared;
  DealDraft? draft;

  PointsResult _answer(String call, [Map<String, dynamic> more = const {}]) {
    calls.add(call);
    final r = next ?? PointsResult({'ok': true, ...more});
    next = null;
    return r;
  }

  @override
  Future<Business?> me() async => missing
      ? null
      : (
          introductions: canStart ? list.where((i) => i.state == IntroductionState.answer).length : 0,
          deals: dealList.where((d) => d.state == 'confirm').length,
          any: list.isNotEmpty || dealList.isNotEmpty
        );

  @override
  Future<IntroductionsHome> home() async {
    if (missing) throw const ClubError(introductionsOff);
    return (canStart: canStart, list: list);
  }

  @override
  Future<DealsHome> deals() async {
    if (missing) throw const ClubError(introductionsOff);
    return (canRecord: canRecord, today: '2026-12-26', currencies: testCurrencies, pairs: pairs, deals: dealList);
  }

  @override
  Future<Contact> ownContact() async => own;

  @override
  Future<PointsResult> start(Who? one, Who two, String why, Contact? contact, String key) async {
    keys.add(key);
    shared = contact;
    return _answer('start:${one?.toJson() ?? 'me'}:${two.toJson()}:$why');
  }

  @override
  Future<PointsResult> accept(String id, Contact contact) async {
    shared = contact;
    return _answer('accept:$id', {'state': 'met'});
  }

  @override
  Future<PointsResult> close(String id) async => _answer('close:$id');

  @override
  Future<PointsResult> thank(String id, String words) async => _answer('thank:$id:$words');

  @override
  Future<PointsResult> saveDeal(Deal? old, String introductionId, DealDraft d, String key) async {
    keys.add(key);
    draft = d;
    return _answer('deal:${old?.id}:$introductionId');
  }

  @override
  Future<PointsResult> answerDeal(Deal deal, String decision, [String reason = '']) async => _answer('$decision:${deal.id}:${deal.rev}:$reason');
}

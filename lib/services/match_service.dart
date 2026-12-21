import 'package:supabase_flutter/supabase_flutter.dart';

/// نوع الخصم في المواجهة.
enum OpponentKind {
  /// لاعب حيّ يلعب الآن.
  human,

  /// جولة مسجّلة لشخص حقيقي لعب نفس الأسئلة سابقًا.
  ghost,

  /// منافس تدريبي — لا يغيّر التقييم ولا يُحتسب للدولة.
  bot;

  static OpponentKind parse(String? v) => switch (v) {
        'human' => OpponentKind.human,
        'ghost' => OpponentKind.ghost,
        _ => OpponentKind.bot,
      };

  bool get isBot => this == OpponentKind.bot;
}

/// خصم المواجهة كما يعرضه الخادم (بلا بيانات حسّاسة).
class MatchOpponent {
  const MatchOpponent({
    required this.handle,
    required this.name,
    required this.rating,
    this.avatarUrl,
    this.countryCode,
  });

  final String handle;
  final String name;
  final int rating;
  final String? avatarUrl;
  final String? countryCode;

  static MatchOpponent? fromMap(Map<String, dynamic>? m) {
    if (m == null) return null;
    return MatchOpponent(
      handle: (m['handle'] ?? '') as String,
      name: (m['name'] ?? '') as String,
      rating: (m['rating'] ?? 1000) as int,
      avatarUrl: m['avatar_url'] as String?,
      countryCode: m['country_code'] as String?,
    );
  }
}

/// سؤال واحد — بلا إجابة صحيحة. الخادم وحده يعرفها.
class MatchQuestion {
  const MatchQuestion({
    required this.id,
    required this.position,
    required this.text,
    required this.options,
  });

  final String id;
  final int position;
  final String text;
  final List<String> options;

  factory MatchQuestion.fromMap(Map<String, dynamic> m) => MatchQuestion(
        id: m['id'] as String,
        position: m['position'] as int,
        text: m['text'] as String,
        options: (m['options'] as List).map((e) => e.toString()).toList(),
      );
}

/// مواجهة جارية.
class MatchSession {
  const MatchSession({
    required this.matchId,
    required this.deadlineAt,
    required this.opponentKind,
    required this.countsForCountry,
    required this.questions,
    this.opponent,
    this.scope,
  });

  final String matchId;
  final DateTime deadlineAt;
  final OpponentKind opponentKind;
  final bool countsForCountry;
  final List<MatchQuestion> questions;
  final MatchOpponent? opponent;
  final String? scope;

  Duration get remaining {
    final d = deadlineAt.difference(DateTime.now());
    return d.isNegative ? Duration.zero : d;
  }

  factory MatchSession.fromMap(Map<String, dynamic> m) => MatchSession(
        matchId: m['match_id'] as String,
        deadlineAt: DateTime.parse(m['deadline_at'] as String).toLocal(),
        opponentKind: OpponentKind.parse(m['opponent_kind'] as String?),
        countsForCountry: (m['counts_for_country'] ?? false) as bool,
        scope: m['scope'] as String?,
        opponent:
            MatchOpponent.fromMap(m['opponent'] as Map<String, dynamic>?),
        questions: ((m['questions'] as List?) ?? const [])
            .map((e) => MatchQuestion.fromMap(e as Map<String, dynamic>))
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position)),
      );
}

/// نتيجة إجابة سؤال واحد — تصل بعد الإجابة فقط.
class AnswerResult {
  const AnswerResult({
    required this.correctIndex,
    required this.isCorrect,
    required this.ms,
  });

  final int correctIndex;
  final bool isCorrect;
  final int ms;

  factory AnswerResult.fromMap(Map<String, dynamic> m) => AnswerResult(
        correctIndex: m['correct_index'] as int,
        isCorrect: (m['is_correct'] ?? false) as bool,
        ms: (m['ms'] ?? 0) as int,
      );
}

/// حالة المواجهة ونتيجتها.
class MatchState {
  const MatchState({
    required this.status,
    required this.isDraw,
    required this.iWon,
    required this.opponentKind,
    required this.countsForCountry,
    this.myCorrect,
    this.oppCorrect,
    this.myMs,
    this.oppMs,
    this.delta,
    this.opponentProgress,
  });

  final String status; // playing · finished · expired
  final bool isDraw;
  final bool iWon;
  final OpponentKind opponentKind;
  final bool countsForCountry;
  final int? myCorrect;
  final int? oppCorrect;
  final int? myMs;
  final int? oppMs;
  final int? delta;

  /// كم سؤالًا أنهى الخصم الحيّ — لشريط التقدّم.
  final int? opponentProgress;

  bool get isFinished => status != 'playing';

  factory MatchState.fromMap(Map<String, dynamic> m) => MatchState(
        status: (m['status'] ?? 'playing') as String,
        isDraw: (m['is_draw'] ?? false) as bool,
        iWon: (m['i_won'] ?? false) as bool,
        opponentKind: OpponentKind.parse(m['opponent_kind'] as String?),
        countsForCountry: (m['counts_for_country'] ?? false) as bool,
        myCorrect: m['my_correct'] as int?,
        oppCorrect: m['opp_correct'] as int?,
        myMs: m['my_ms'] as int?,
        oppMs: m['opp_ms'] as int?,
        delta: m['delta'] as int?,
        opponentProgress: m['opponent_progress'] as int?,
      );
}

/// المواجهة المعرفية — خمسة أسئلة ضد خصم من أي دولة.
///
/// كل الحسم في الخادم: الإجابة الصحيحة لا تصل الجهاز قبل الإجابة،
/// والزمن يُختم في الخادم لا هنا.
class MatchService {
  MatchService._();
  static final instance = MatchService._();

  SupabaseClient get _db => Supabase.instance.client;

  /// مدة السؤال الواحد كما يفرضها الخادم.
  static const questionSeconds = 10;

  /// عدد أسئلة المواجهة.
  static const questionCount = 5;

  // ── الطابور ──────────────────────────────────────────────

  /// يدخل طابور الانتظار ليلتقطه خصم حيّ.
  Future<void> enqueue() => _db.rpc('match_enqueue');

  /// يخرج من الطابور (عند إلغاء البحث).
  Future<void> dequeue() => _db.rpc('match_dequeue');

  // ── المواجهة ─────────────────────────────────────────────

  /// يبدأ مواجهة: خصم حيّ إن وُجد، وإلا جولة مسجّلة، وإلا تدريب.
  Future<MatchSession> start() async {
    final res = await _db.rpc('match_start');
    if (res == null) throw StateError('تعذّر بدء المواجهة');
    return MatchSession.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// المواجهة الجارية إن وُجدت — يستدعيها المنتظِر في الطابور.
  Future<MatchSession?> current() async {
    final res = await _db.rpc('match_current');
    if (res == null) return null;
    return MatchSession.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// يرسل إجابة سؤال. [position] من ١ إلى ٥، و[choice] من ٠ إلى ٣،
  /// أو `null` إذا انتهى الوقت بلا إجابة — فيحتسبها الخادم خطأً.
  Future<AnswerResult> answer({
    required String matchId,
    required int position,
    required int? choice,
  }) async {
    final res = await _db.rpc('match_answer', params: {
      'p_match': matchId,
      'p_position': position,
      'p_choice': choice,
    });
    return AnswerResult.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// حالة المواجهة — للاستطلاع أثناء انتظار الخصم وبعد النهاية.
  Future<MatchState> state(String matchId) async {
    final res = await _db.rpc('match_state', params: {'p_match': matchId});
    if (res == null) throw StateError('المواجهة غير موجودة');
    return MatchState.fromMap(Map<String, dynamic>.from(res as Map));
  }

  /// ينتظر نتيجة المواجهة بالاستطلاع كل ثانيتين حتى تُحسم.
  ///
  /// لا بث حيّ — طلبات صغيرة متباعدة، وأرخص بكثير.
  Stream<MatchState> watch(String matchId) async* {
    while (true) {
      final s = await state(matchId);
      yield s;
      if (s.isFinished) return;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/match_service.dart';
import '../theme/app_theme.dart';
import '../widgets/clash_overlay.dart';
import '../widgets/victory_overlay.dart';

/// علم الدولة من رمزها (SA ← 🇸🇦)
String flagOf(String? code) {
  if (code == null || code.length != 2) return '🏳️';
  return String.fromCharCodes(
    code.toUpperCase().codeUnits.map((c) => 0x1F1E6 + c - 65),
  );
}

// ════════════════════════════════════════════════════════════
// تبويب المواجهة
// ════════════════════════════════════════════════════════════

class MatchScreen extends StatefulWidget {
  const MatchScreen({super.key});

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  Map<String, dynamic>? _me;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid != null) {
        _me = await Supabase.instance.client
            .from('profiles')
            .select('rating, matches_count, wins, losses, country_code')
            .eq('id', uid)
            .maybeSingle();
      }
    } catch (_) {
      // تجاهل — تُعرض القيم الافتراضية
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _play() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const MatchPlayScreen(),
      ),
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final rating = (_me?['rating'] ?? 1000) as int;
    final played = (_me?['matches_count'] ?? 0) as int;
    final wins = (_me?['wins'] ?? 0) as int;
    final losses = (_me?['losses'] ?? 0) as int;
    final country = _me?['country_code'] as String?;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'النزال',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColors.text,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(AppSizes.screenPadding),
                children: [
                  _ratingCard(rating, country),
                  const SizedBox(height: 22),
                  _playButton(),
                  const SizedBox(height: 22),
                  _statsRow(played, wins, losses),
                  const SizedBox(height: 28),
                  _howItWorks(),
                ],
              ),
            ),
    );
  }

  Widget _ratingCard(int rating, String? country) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 20),
      decoration: BoxDecoration(
        gradient: AppTheme.brandGradient,
        borderRadius: BorderRadius.circular(AppSizes.radiusMedia + 4),
        boxShadow: [
          BoxShadow(
            color: AppColors.brand.withOpacity(0.3),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Text(flagOf(country), style: const TextStyle(fontSize: 34)),
          const SizedBox(height: 10),
          Text(
            '$rating',
            style: const TextStyle(
              fontSize: 46,
              fontWeight: FontWeight.w900,
              height: 1.1,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'تقييمك',
            style: TextStyle(
              fontSize: 13,
              height: 1.6,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  Widget _playButton() {
    return SizedBox(
      height: 62,
      child: Material(
        color: AppColors.text,
        borderRadius: BorderRadius.circular(AppSizes.radiusPill),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppSizes.radiusPill),
          onTap: _play,
          child: const Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.bolt_rounded, color: Colors.white, size: 22),
                SizedBox(width: 9),
                Text(
                  'ابدأ المواجهة',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statsRow(int played, int wins, int losses) {
    Widget cell(String label, String value) => Expanded(
          child: Column(
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(AppSizes.radiusMedia),
      ),
      child: Row(
        children: [
          cell('مواجهات', '$played'),
          cell('فوز', '$wins'),
          cell('خسارة', '$losses'),
        ],
      ),
    );
  }

  Widget _howItWorks() {
    const items = [
      'خمسة أسئلة ضد خصم من أي دولة',
      'عشر ثوانٍ لكل سؤال',
      'الأكثر صحيحة يفوز — وعند التعادل الأسرع',
      'نتيجتك تُحتسب لك ولمنطقتك ولدولتك',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'كيف تعمل؟',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppColors.text,
          ),
        ),
        const SizedBox(height: 12),
        for (final t in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Icon(Icons.circle, size: 6, color: AppColors.brand),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    t,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.7,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ════════════════════════════════════════════════════════════
// المواجهة نفسها: بحث ← سيوف ← أسئلة ← نتيجة
// ════════════════════════════════════════════════════════════

enum _Phase { searching, playing, finished, error }

class MatchPlayScreen extends StatefulWidget {
  const MatchPlayScreen({super.key});

  @override
  State<MatchPlayScreen> createState() => _MatchPlayScreenState();
}

class _MatchPlayScreenState extends State<MatchPlayScreen> {
  final _svc = MatchService.instance;

  _Phase _phase = _Phase.searching;
  MatchSession? _session;
  MatchState? _result;
  String _error = '';

  int _index = 0; // السؤال الحالي (٠-٤)
  int? _chosen; // اختيار المستخدم للسؤال الحالي
  int? _correct; // الإجابة الصحيحة بعد الكشف
  int _myCorrect = 0;

  Timer? _tick;
  int _left = MatchService.questionSeconds;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  // ── البحث عن خصم ───────────────────────────────────────────

  Future<void> _search() async {
    try {
      // مواجهة معلّقة؟ أكملها
      final existing = await _svc.current();
      if (existing != null) {
        await _begin(existing);
        return;
      }

      // ادخل الطابور وانتظر خصمًا حيًّا بضع ثوانٍ
      await _svc.enqueue();
      for (var i = 0; i < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1400));
        if (!mounted) return;
        final picked = await _svc.current();
        if (picked != null) {
          await _begin(picked);
          return;
        }
      }

      // لا أحد: شبح أو تدريب
      final s = await _svc.start();
      if (!mounted) return;
      _begin(s);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _error = '$e';
      });
    }
  }

  Future<void> _begin(MatchSession s) async {
    await _svc.dequeue().catchError((_) {});
    if (!mounted) return;

    // مشهد السيوف — كما كان في النزال
    await ClashOverlay.show(context);
    if (!mounted) return;

    setState(() {
      _session = s;
      _phase = _Phase.playing;
      _index = 0;
      _myCorrect = 0;
    });
    _startTimer();
  }

  // ── المؤقّت ────────────────────────────────────────────────

  void _startTimer() {
    _tick?.cancel();
    _left = MatchService.questionSeconds;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _left--);
      if (_left <= 0) {
        t.cancel();
        _submit(null); // انتهى الوقت — بلا إجابة
      }
    });
  }

  // ── الإجابة ────────────────────────────────────────────────

  Future<void> _submit(int? choice) async {
    if (_chosen != null) return; // أُجيب مسبقًا
    _tick?.cancel();
    final s = _session!;
    final q = s.questions[_index];

    setState(() => _chosen = choice ?? -1);

    try {
      final res = await _svc.answer(
        matchId: s.matchId,
        position: q.position,
        choice: choice,
      );
      if (!mounted) return;
      setState(() {
        _correct = res.correctIndex;
        if (res.isCorrect) _myCorrect++;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _correct = null);
    }

    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!mounted) return;

    if (_index < MatchService.questionCount - 1) {
      setState(() {
        _index++;
        _chosen = null;
        _correct = null;
      });
      _startTimer();
    } else {
      _finish();
    }
  }

  // ── النهاية ────────────────────────────────────────────────

  Future<void> _finish() async {
    setState(() => _phase = _Phase.finished);
    try {
      await for (final st in _svc.watch(_session!.matchId)) {
        if (!mounted) return;
        setState(() => _result = st);
        if (st.isFinished) break;
      }
    } catch (_) {
      // تبقى الشاشة على آخر حالة معروفة
    }

    final r = _result;
    if (!mounted || r == null || !r.iWon) return;
    await VictoryOverlay.show(context, points: r.delta ?? 0);
  }

  Future<void> _again() async {
    _tick?.cancel();
    setState(() {
      _phase = _Phase.searching;
      _session = null;
      _result = null;
      _index = 0;
      _chosen = null;
      _correct = null;
      _myCorrect = 0;
    });
    await _search();
  }

  // ── البناء ─────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: AppColors.text),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: SafeArea(
        child: switch (_phase) {
          _Phase.searching => _searching(),
          _Phase.playing => _playing(),
          _Phase.finished => _finished(),
          _Phase.error => _errorView(),
        },
      ),
    );
  }

  Widget _searching() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: AppColors.brand),
          SizedBox(height: 20),
          Text(
            'نبحث لك عن خصم…',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline,
                size: 40, color: AppColors.textMuted),
            const SizedBox(height: 14),
            Text(
              _error.contains('أسئلة')
                  ? 'لا توجد أسئلة كافية بلغتك بعد'
                  : 'تعذّر بدء المواجهة',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                height: 1.7,
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: 18),
            TextButton(
              onPressed: _again,
              child: const Text('حاول مرة أخرى'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _playing() {
    final s = _session!;
    final q = s.questions[_index];

    return Column(
      children: [
        _header(s),
        const SizedBox(height: 10),
        _timerBar(),
        const SizedBox(height: 26),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Text(
            'السؤال ${_index + 1} من ${MatchService.questionCount}',
            style: const TextStyle(
              fontSize: 12,
              height: 1.6,
              color: AppColors.textMuted,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Text(
            q.text,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              height: 1.6,
              color: AppColors.text,
            ),
          ),
        ),
        const SizedBox(height: 26),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            itemCount: q.options.length,
            separatorBuilder: (_, __) => const SizedBox(height: 11),
            itemBuilder: (_, i) => _option(q.options[i], i),
          ),
        ),
      ],
    );
  }

  Widget _header(MatchSession s) {
    final opp = s.opponent;
    final label = switch (s.opponentKind) {
      OpponentKind.bot => 'منافس تدريبي',
      _ => opp?.name ?? '—',
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Row(
        children: [
          Text('أنت  $_myCorrect',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: AppColors.brand,
              )),
          const Spacer(),
          if (s.opponentKind != OpponentKind.bot)
            Text(flagOf(opp?.countryCode),
                style: const TextStyle(fontSize: 18)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _timerBar() {
    final p = _left / MatchService.questionSeconds;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: LinearProgressIndicator(
          value: p.clamp(0, 1).toDouble(),
          minHeight: 7,
          backgroundColor: AppColors.border,
          valueColor: AlwaysStoppedAnimation(
            p > 0.3 ? AppColors.brand : AppColors.like,
          ),
        ),
      ),
    );
  }

  Widget _option(String text, int i) {
    final revealed = _correct != null;
    final isChosen = _chosen == i;
    final isRight = revealed && _correct == i;
    final isWrong = revealed && isChosen && _correct != i;

    Color bg = AppColors.background;
    Color border = AppColors.border;
    Color fg = AppColors.text;

    if (isRight) {
      bg = AppColors.reshare.withOpacity(0.12);
      border = AppColors.reshare;
      fg = AppColors.reshare;
    } else if (isWrong) {
      bg = AppColors.like.withOpacity(0.12);
      border = AppColors.like;
      fg = AppColors.like;
    } else if (isChosen) {
      bg = AppColors.brandSoft;
      border = AppColors.brand;
    }

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(AppSizes.radiusMedia),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radiusMedia),
        onTap: _chosen == null ? () => _submit(i) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSizes.radiusMedia),
            border: Border.all(color: border, width: 1.4),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.6,
                    color: fg,
                  ),
                ),
              ),
              if (isRight)
                const Icon(Icons.check_circle,
                    size: 20, color: AppColors.reshare),
              if (isWrong)
                const Icon(Icons.cancel, size: 20, color: AppColors.like),
            ],
          ),
        ),
      ),
    );
  }

  Widget _finished() {
    final r = _result;
    final s = _session!;

    if (r == null || !r.isFinished) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.brand),
            SizedBox(height: 18),
            Text(
              'ننتظر الخصم…',
              style: TextStyle(fontSize: 15, color: AppColors.textMuted),
            ),
          ],
        ),
      );
    }

    final title = r.isDraw ? 'تعادل' : (r.iWon ? 'فزت' : 'خسرت');
    final color = r.isDraw
        ? AppColors.textMuted
        : (r.iWon ? AppColors.reshare : AppColors.like);
    final delta = r.delta ?? 0;

    return ListView(
      padding: const EdgeInsets.all(26),
      children: [
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 38,
            fontWeight: FontWeight.w900,
            height: 1.3,
            color: color,
          ),
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _score('أنت', r.myCorrect ?? 0, AppColors.brand),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18),
              child: Text('—',
                  style: TextStyle(fontSize: 26, color: AppColors.textMuted)),
            ),
            _score(
              s.opponentKind == OpponentKind.bot
                  ? 'التدريب'
                  : (s.opponent?.name ?? 'الخصم'),
              r.oppCorrect ?? 0,
              AppColors.textMuted,
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (r.opponentKind == OpponentKind.bot)
          const Text(
            'مواجهة تدريب — لا تغيّر تقييمك ولا تُحتسب لدولتك',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              height: 1.7,
              color: AppColors.textMuted,
            ),
          )
        else
          Text(
            '${delta >= 0 ? '+' : ''}$delta تقييم',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: delta >= 0 ? AppColors.reshare : AppColors.like,
            ),
          ),
        const SizedBox(height: 34),
        SizedBox(
          height: 56,
          child: Material(
            color: AppColors.text,
            borderRadius: BorderRadius.circular(AppSizes.radiusPill),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppSizes.radiusPill),
              onTap: _again,
              child: const Center(
                child: Text(
                  'العب ضد غريب آخر',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }

  Widget _score(String label, int value, Color color) {
    return Column(
      children: [
        Text(
          '$value',
          style: TextStyle(
            fontSize: 40,
            fontWeight: FontWeight.w900,
            height: 1.1,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 110,
          child: Text(
            label,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              height: 1.6,
              color: AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}

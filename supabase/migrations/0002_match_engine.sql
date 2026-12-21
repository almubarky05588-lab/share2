-- ============================================================
-- M2 — محرّك المباراة
--
-- كل الحسم في الخادم. العميل لا يرى correct_index أبدًا،
-- ولا يحسب الوقت بنفسه. الدوال كلها SECURITY DEFINER،
-- والجداول الحساسة بلا سياسات RLS فلا تُقرأ إلا عبرها.
--
-- الدوال المتاحة للعميل:
--   match_enqueue()   دخول طابور الانتظار
--   match_dequeue()   الخروج منه
--   match_start()     بدء مباراة (خصم حي أو شبح أو تدريب)
--   match_current()   المباراة الجارية (يستدعيها المنتظِر)
--   match_answer()    إجابة سؤال
--   match_state()     حالة المباراة والنتيجة
--
-- دوال داخلية (ممنوعة على العميل):
--   pick_questions · match_payload · match_resolve · expire_matches · decay_inactive
-- ============================================================

-- نوع الخصم: human حي · ghost جولة مسجّلة لشخص حقيقي · bot تدريب
alter table public.matches
  add column if not exists opponent_kind text not null default 'human';
alter table public.matches drop constraint if exists matches_opponent_present;
alter table public.matches drop constraint if exists matches_opponent_kind_chk;
alter table public.matches add constraint matches_opponent_kind_chk
  check (opponent_kind in ('human','ghost','bot'));

-- ------------------------------------------------------------
-- Elo
-- ------------------------------------------------------------
create or replace function public.elo_delta(ra int, rb int, score numeric, k int)
returns int language sql immutable as $$
  select round(k * (score - 1.0 / (1.0 + power(10.0, (rb - ra)::numeric / 400.0))))::int;
$$;

-- ------------------------------------------------------------
-- اختيار خمسة أسئلة لم يرها أيٌّ من الطرفين
-- ------------------------------------------------------------
create or replace function public.pick_questions(p_lang text, p_scope text, p_country text, p_users uuid[])
returns uuid[] language sql security definer set search_path = public as $$
  with fresh as (
    select q.id from public.questions q
     where q.lang = p_lang and q.status = 'active' and q.scope = p_scope
       and (p_scope <> 'local' or q.country_code = p_country)
       and not exists (select 1 from public.question_seen s
                        where s.question_id = q.id and s.user_id = any(p_users))
     order by random() limit 5
  ), fb as (
    select q.id from public.questions q
     where q.lang = p_lang and q.status = 'active' and q.scope = p_scope
       and (p_scope <> 'local' or q.country_code = p_country)
     order by random() limit 5
  )
  select case when (select count(*) from fresh) = 5
              then array(select id from fresh)
              else array(select id from fb) end;
$$;

-- ------------------------------------------------------------
-- حمولة المباراة المرسلة للعميل — بلا إجابات
-- ------------------------------------------------------------
create or replace function public.match_payload(p_match uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.matches%rowtype; v_opp jsonb;
begin
  select * into m from public.matches where id = p_match;
  if not found then return null; end if;

  if m.opponent_kind = 'human' then
    select jsonb_build_object('handle',handle,'name',name,'avatar_url',avatar_url,
                              'country_code',country_code,'rating',rating)
      into v_opp from public.profiles
     where id = case when m.player_a = auth.uid() then m.player_b else m.player_a end;
  elsif m.opponent_kind = 'ghost' then
    select jsonb_build_object('handle',p.handle,'name',p.name,'avatar_url',p.avatar_url,
                              'country_code',p.country_code,'rating',g.rating)
      into v_opp from public.ghost_runs g join public.profiles p on p.id = g.user_id
     where g.id = m.ghost_run_id;
  else
    v_opp := null;   -- تدريب: الواجهة تعرضه «منافس تدريبي»
  end if;

  return jsonb_build_object(
    'match_id', m.id,
    'deadline_at', m.deadline_at,
    'scope', m.scope,
    'opponent_kind', m.opponent_kind,
    'counts_for_country', m.counts_for_country,
    'opponent', v_opp,
    'questions', (
      select jsonb_agg(jsonb_build_object('position',t.pos,'id',q.id,'text',q.text,'options',q.options)
                       order by t.pos)
        from unnest(m.question_ids) with ordinality as t(qid,pos)
        join public.questions q on q.id = t.qid)
  );
end $$;

create or replace function public.match_current()
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  select id into v_id from public.matches
   where status = 'playing' and deadline_at > now()
     and (player_a = auth.uid() or player_b = auth.uid())
   order by created_at desc limit 1;
  if v_id is null then return null; end if;
  return public.match_payload(v_id);
end $$;

-- ------------------------------------------------------------
-- بدء مباراة
-- ------------------------------------------------------------
create or replace function public.match_start()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_lang text; v_country text; v_rating int;
  v_opp uuid; v_ghost uuid; v_kind text; v_scope text;
  v_qids uuid[]; v_match uuid; v_existing uuid;
begin
  if v_uid is null then raise exception 'auth required'; end if;

  update public.matches set status = 'expired'
   where status = 'playing' and deadline_at < now()
     and (player_a = v_uid or player_b = v_uid);

  select id into v_existing from public.matches
   where status = 'playing' and deadline_at > now()
     and (player_a = v_uid or player_b = v_uid) limit 1;
  if v_existing is not null then return public.match_payload(v_existing); end if;

  select lang, country_code, rating into v_lang, v_country, v_rating
    from public.profiles where id = v_uid;
  v_lang := coalesce(v_lang, 'ar');

  -- ١ · خصم حي ينتظر بنفس اللغة وأقرب تقييم
  select user_id into v_opp from public.match_queue
   where lang = v_lang and user_id <> v_uid
     and created_at > now() - interval '30 seconds'
     and not exists (select 1 from public.blocks b
        where (b.blocker_id = v_uid and b.blocked_id = match_queue.user_id)
           or (b.blocked_id = v_uid and b.blocker_id = match_queue.user_id))
   order by abs(rating - v_rating), created_at
   limit 1 for update skip locked;

  if v_opp is not null then
    delete from public.match_queue where user_id = v_opp;
    v_kind := 'human';
    select case when p.country_code is not distinct from v_country and v_country is not null
                then 'local' else 'neutral' end
      into v_scope from public.profiles p where p.id = v_opp;
    v_qids := public.pick_questions(v_lang, v_scope, v_country, array[v_uid, v_opp]);
  else
    -- ٢ · شبح: جولة حقيقية مسجّلة، بأسئلة لم يرها اللاعب
    select g.id, g.question_ids into v_ghost, v_qids
      from public.ghost_runs g
     where g.lang = v_lang and g.user_id <> v_uid
       and not exists (select 1 from public.question_seen s
                        where s.user_id = v_uid and s.question_id = any(g.question_ids))
     order by abs(g.rating - v_rating), random() limit 1;

    if v_ghost is not null then
      v_kind := 'ghost'; v_scope := 'neutral';
    else
      -- ٣ · لا أحد بعد: مباراة تدريب لا تمسّ التقييم ولا تُحتسب للدولة
      v_kind := 'bot';   v_scope := 'neutral';
      v_qids := public.pick_questions(v_lang, 'neutral', null, array[v_uid]);
    end if;
  end if;

  if coalesce(array_length(v_qids, 1), 0) <> 5 then
    raise exception 'لا توجد أسئلة كافية باللغة %', v_lang;
  end if;

  insert into public.matches(player_a, player_b, ghost_run_id, lang, scope,
                             question_ids, opponent_kind, counts_for_country)
  values (v_uid, v_opp, v_ghost, v_lang, v_scope, v_qids, v_kind, v_kind <> 'bot')
  returning id into v_match;

  -- السؤال الأول يُختم وقته الآن في الخادم
  insert into public.match_answers(match_id, user_id, question_id, position, sent_at)
  values (v_match, v_uid, v_qids[1], 1, now());
  if v_opp is not null then
    insert into public.match_answers(match_id, user_id, question_id, position, sent_at)
    values (v_match, v_opp, v_qids[1], 1, now());
  end if;

  delete from public.match_queue where user_id = v_uid;
  return public.match_payload(v_match);
end $$;

create or replace function public.match_enqueue()
returns void language plpgsql security definer set search_path = public as $$
begin
  insert into public.match_queue(user_id, lang, country_code, rating)
  select id, coalesce(lang,'ar'), country_code, rating
    from public.profiles where id = auth.uid()
  on conflict (user_id) do update set created_at = now();
end $$;

create or replace function public.match_dequeue()
returns void language sql security definer set search_path = public as $$
  delete from public.match_queue where user_id = auth.uid();
$$;

-- ------------------------------------------------------------
-- الحسم والتقييم
-- ------------------------------------------------------------
create or replace function public.match_resolve(p_match uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  m public.matches%rowtype;
  v_ca int; v_cb int; v_ta int; v_tb int; v_na int; v_nb int;
  v_a_done bool; v_b_done bool;
  v_ra int; v_rb int; v_k int; v_score numeric; v_factor numeric;
  v_repeats int; v_winner uuid; v_draw bool; v_da int; v_db int;
begin
  select * into m from public.matches where id = p_match for update;
  if not found or m.status <> 'playing' then return; end if;

  select count(*) filter (where is_correct), coalesce(sum(coalesce(ms,10000)),0),
         count(*) filter (where answered_at is not null)
    into v_ca, v_ta, v_na
    from public.match_answers where match_id = p_match and user_id = m.player_a;
  -- الأسئلة غير المخدومة تُحسب بالحد الأقصى
  v_ta := v_ta + (5 - coalesce((select count(*) from public.match_answers
                                 where match_id = p_match and user_id = m.player_a), 0)) * 10000;
  v_a_done := (v_na = 5);

  if m.opponent_kind = 'human' then
    select count(*) filter (where is_correct), coalesce(sum(coalesce(ms,10000)),0),
           count(*) filter (where answered_at is not null)
      into v_cb, v_tb, v_nb
      from public.match_answers where match_id = p_match and user_id = m.player_b;
    v_tb := v_tb + (5 - coalesce((select count(*) from public.match_answers
                                   where match_id = p_match and user_id = m.player_b), 0)) * 10000;
    v_b_done := (v_nb = 5);
    if not (v_a_done and v_b_done) and now() < m.deadline_at then return; end if;
  else
    if not v_a_done and now() < m.deadline_at then return; end if;
    if m.opponent_kind = 'ghost' then
      select correct_count, total_ms, rating into v_cb, v_tb, v_rb
        from public.ghost_runs where id = m.ghost_run_id;
    else
      v_cb := 1 + floor(random() * 4)::int;
      v_tb := 15000 + floor(random() * 15000)::int;
      v_rb := 1000;
    end if;
  end if;

  -- الأكثر صحيحة، ثم الأقل زمنًا، ثم تعادل
  if    v_ca > v_cb then v_winner := m.player_a;
  elsif v_cb > v_ca then v_winner := m.player_b;
  elsif v_ta < v_tb then v_winner := m.player_a;
  elsif v_tb < v_ta then v_winner := m.player_b;
  else  v_draw := true; end if;
  v_draw := coalesce(v_draw, false);

  select rating, case when matches_count < 30 then 32 else 16 end
    into v_ra, v_k from public.profiles where id = m.player_a;

  if m.opponent_kind = 'human' then
    select rating into v_rb from public.profiles where id = m.player_b;
    -- تناقص المكسب من نفس الخصم خلال ٧ أيام
    select count(*) into v_repeats from public.matches x
     where x.status = 'finished' and x.created_at > now() - interval '7 days'
       and ((x.player_a = m.player_a and x.player_b = m.player_b)
         or (x.player_a = m.player_b and x.player_b = m.player_a));
    v_factor := case v_repeats when 0 then 1 when 1 then 0.5 when 2 then 0.25 else 0 end;
  elsif m.opponent_kind = 'ghost' then
    v_factor := 1;
  else
    v_factor := 0;   -- تدريب: لا يمسّ التقييم
  end if;

  v_score := case when v_draw then 0.5 when v_winner = m.player_a then 1 else 0 end;
  v_da := round(public.elo_delta(v_ra, v_rb, v_score, v_k) * v_factor);

  update public.profiles set
    rating        = greatest(800, rating + v_da),
    matches_count = matches_count + 1,
    wins          = wins   + case when v_winner = m.player_a then 1 else 0 end,
    losses        = losses + case when (not v_draw) and v_winner is distinct from m.player_a then 1 else 0 end,
    draws         = draws  + case when v_draw then 1 else 0 end,
    last_played_at = now()
  where id = m.player_a;

  if m.opponent_kind = 'human' then
    v_db := round(public.elo_delta(v_rb, v_ra, 1 - v_score,
             (select case when matches_count < 30 then 32 else 16 end
                from public.profiles where id = m.player_b)) * v_factor);
    update public.profiles set
      rating        = greatest(800, rating + v_db),
      matches_count = matches_count + 1,
      wins          = wins   + case when v_winner = m.player_b then 1 else 0 end,
      losses        = losses + case when (not v_draw) and v_winner is distinct from m.player_b then 1 else 0 end,
      draws         = draws  + case when v_draw then 1 else 0 end,
      last_played_at = now()
    where id = m.player_b;
  end if;

  update public.matches set
    status = 'finished', winner_id = case when v_draw then null else v_winner end,
    is_draw = v_draw, correct_a = v_ca, correct_b = v_cb,
    total_ms_a = v_ta, total_ms_b = v_tb, delta_a = v_da, delta_b = v_db
  where id = p_match;

  -- جولة اللاعب تُحفظ شبحًا لمن يأتي بعده
  if v_a_done then
    insert into public.ghost_runs(user_id, lang, question_ids, answers, correct_count, total_ms, rating)
    select m.player_a, m.lang, m.question_ids,
           coalesce(jsonb_agg(jsonb_build_object('q',question_id,'choice',chosen_index,
                                                 'correct',is_correct,'ms',ms) order by position), '[]'::jsonb),
           v_ca, v_ta, v_ra
      from public.match_answers where match_id = p_match and user_id = m.player_a;
  end if;
end $$;

-- ------------------------------------------------------------
-- إجابة سؤال
-- ------------------------------------------------------------
create or replace function public.match_answer(p_match uuid, p_position smallint, p_choice smallint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  m public.matches%rowtype;
  a public.match_answers%rowtype;
  v_correct smallint; v_ms int;
begin
  if v_uid is null then raise exception 'auth required'; end if;
  select * into m from public.matches where id = p_match for update;
  if not found then raise exception 'match not found'; end if;
  if m.player_a <> v_uid and m.player_b is distinct from v_uid then
    raise exception 'not your match'; end if;
  if m.status <> 'playing' then raise exception 'match closed'; end if;
  if now() > m.deadline_at then
    perform public.match_resolve(p_match);
    raise exception 'deadline passed';
  end if;

  select * into a from public.match_answers
   where match_id = p_match and user_id = v_uid and position = p_position;
  if not found or a.answered_at is not null then raise exception 'bad position'; end if;

  select correct_index into v_correct from public.questions where id = a.question_id;

  -- الزمن من ختم الخادم وحده: أقل من ٤٠٠ مللي غير ممكن بشريًا، وأكثر من ١٠ ثوانٍ مرفوض
  v_ms := least(10000, greatest(400, (extract(epoch from (now() - a.sent_at)) * 1000)::int));

  update public.match_answers
     set chosen_index = p_choice, answered_at = now(), ms = v_ms,
         is_correct = (p_choice = v_correct)
   where match_id = p_match and user_id = v_uid and position = p_position;

  insert into public.question_seen(user_id, question_id)
  values (v_uid, a.question_id) on conflict do nothing;

  update public.questions
     set times_served = times_served + 1,
         times_correct = times_correct + case when p_choice = v_correct then 1 else 0 end
   where id = a.question_id;

  if p_position < 5 then
    insert into public.match_answers(match_id, user_id, question_id, position, sent_at)
    values (p_match, v_uid, m.question_ids[p_position + 1], p_position + 1, now())
    on conflict do nothing;
  else
    perform public.match_resolve(p_match);
  end if;

  return jsonb_build_object('correct_index', v_correct,
                            'is_correct', p_choice = v_correct, 'ms', v_ms);
end $$;

-- ------------------------------------------------------------
-- حالة المباراة
-- ------------------------------------------------------------
create or replace function public.match_state(p_match uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.matches%rowtype; v_me_delta int; v_opp_progress int;
begin
  select * into m from public.matches where id = p_match;
  if not found then return null; end if;
  if m.player_a <> auth.uid() and m.player_b is distinct from auth.uid() then
    raise exception 'not your match'; end if;

  if m.status = 'playing' and now() > m.deadline_at then
    perform public.match_resolve(p_match);
    select * into m from public.matches where id = p_match;
  end if;

  if m.opponent_kind = 'human' then
    select count(*) filter (where answered_at is not null) into v_opp_progress
      from public.match_answers where match_id = p_match
        and user_id = case when m.player_a = auth.uid() then m.player_b else m.player_a end;
  else
    v_opp_progress := null;
  end if;

  v_me_delta := case when m.player_a = auth.uid() then m.delta_a else m.delta_b end;

  return jsonb_build_object(
    'status', m.status,
    'is_draw', m.is_draw,
    'i_won', m.winner_id = auth.uid(),
    'my_correct',  case when m.player_a = auth.uid() then m.correct_a else m.correct_b end,
    'opp_correct', case when m.player_a = auth.uid() then m.correct_b else m.correct_a end,
    'my_ms',       case when m.player_a = auth.uid() then m.total_ms_a else m.total_ms_b end,
    'opp_ms',      case when m.player_a = auth.uid() then m.total_ms_b else m.total_ms_a end,
    'delta', v_me_delta,
    'opponent_progress', v_opp_progress,
    'opponent_kind', m.opponent_kind,
    'counts_for_country', m.counts_for_country);
end $$;

-- ------------------------------------------------------------
-- مهام دورية (cron)
-- ------------------------------------------------------------
create or replace function public.expire_matches()
returns int language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in select id from public.matches where status = 'playing' and deadline_at < now() loop
    perform public.match_resolve(r.id);
    n := n + 1;
  end loop;
  delete from public.match_queue where created_at < now() - interval '2 minutes';
  return n;
end $$;

create or replace function public.decay_inactive()
returns int language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update public.profiles
     set rating = greatest(800, rating - 5)
   where last_played_at is not null
     and last_played_at < now() - interval '3 days'
     and rating > 800
     and deleted_at is null;
  get diagnostics n = row_count;
  return n;
end $$;

-- ------------------------------------------------------------
-- الصلاحيات
-- ------------------------------------------------------------
revoke all on function public.pick_questions(text,text,text,uuid[]) from public, anon, authenticated;
revoke all on function public.match_resolve(uuid)                  from public, anon, authenticated;
revoke all on function public.match_payload(uuid)                  from public, anon, authenticated;
revoke all on function public.expire_matches()                     from public, anon, authenticated;
revoke all on function public.decay_inactive()                     from public, anon, authenticated;

grant execute on function public.match_start()                          to authenticated;
grant execute on function public.match_enqueue()                        to authenticated;
grant execute on function public.match_dequeue()                        to authenticated;
grant execute on function public.match_current()                        to authenticated;
grant execute on function public.match_answer(uuid, smallint, smallint) to authenticated;
grant execute on function public.match_state(uuid)                      to authenticated;

-- ============================================================
-- ملاحظات
--
-- · الإقران حاليًا **بنفس اللغة**. المواجهة بين لغتين مختلفتين
--   تحتاج أسئلة متكافئة مربوطة بـ source_question_id — تُضاف في M5.
-- · مباراة التدريب (bot) لا تغيّر التقييم ولا تُحتسب للدولة،
--   وتُعرض في الواجهة باسم «منافس تدريبي» لا كشخص حقيقي.
-- · expire_matches و decay_inactive تُجدولان عبر pg_cron:
--     expire_matches  كل دقيقة
--     decay_inactive  يوميًا
-- · order by random() في pick_questions يكفي حتى عشرات الآلاف من الأسئلة،
--   ويُستبدل لاحقًا بعيّنة عشوائية مفهرسة.
-- ============================================================

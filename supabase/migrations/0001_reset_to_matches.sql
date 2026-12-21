-- ============================================================
-- M1 — إعادة بناء قاعدة البيانات
-- يحذف نظام النزال القديم (الحجج، التصويت، الرتب، الموجة، الغنيمة، التحكيم)
-- وينشئ نظام المواجهات المعرفية بين الدول والمناطق.
--
-- مكتوب على الحالة الفعلية لقاعدة mxtyhuddoeywdlhcejgg (ديسمبر 2026).
-- يُنفَّذ مرة واحدة. آمن للإعادة (IF EXISTS / IF NOT EXISTS).
-- ============================================================

begin;

-- ------------------------------------------------------------
-- ١ · حذف العروض المعتمِدة على القديم (تُعاد في القسم ٧)
-- ------------------------------------------------------------
drop view if exists public.spoil_audience cascade;
drop view if exists public.posts_feed cascade;

-- ------------------------------------------------------------
-- ٢ · حذف جداول النظام القديم
-- ------------------------------------------------------------
drop table if exists public.battle_arguments cascade;
drop table if exists public.battle_votes     cascade;
drop table if exists public.battles          cascade;

drop table if exists public.post_spoils      cascade;
drop table if exists public.spoils           cascade;

drop table if exists public.jump_transfers   cascade;
drop table if exists public.jump_listings    cascade;
drop table if exists public.jumps            cascade;

drop table if exists public.dispute_evidence cascade;
drop table if exists public.disputes         cascade;

-- عمود الموجة في المنشورات
alter table public.posts drop column if exists wave_id;

-- ------------------------------------------------------------
-- ٣ · تعديل profiles
-- ------------------------------------------------------------
alter table public.profiles drop column if exists battle_points;
alter table public.profiles drop column if exists battles_count;
alter table public.profiles drop column if exists battles_won;

alter table public.profiles
  add column if not exists country_code      text,
  add column if not exists region_code       text,
  add column if not exists lang              text    not null default 'ar',
  add column if not exists rating            integer not null default 1000,
  add column if not exists matches_count     integer not null default 0,
  add column if not exists wins              integer not null default 0,
  add column if not exists losses            integer not null default 0,
  add column if not exists draws             integer not null default 0,
  add column if not exists last_played_at    timestamptz,
  add column if not exists country_locked_at timestamptz;

create index if not exists profiles_country_rating_idx
  on public.profiles (country_code, rating desc)
  where deleted_at is null and banned is not true;

create index if not exists profiles_region_rating_idx
  on public.profiles (region_code, rating desc)
  where deleted_at is null and banned is not true;

-- لغة المنشور (لنظام الترجمة)
alter table public.posts
  add column if not exists lang text;

-- ------------------------------------------------------------
-- ٤ · الدول والمناطق
-- ------------------------------------------------------------
create table if not exists public.countries (
  code           text primary key,              -- SA, EG, BR ...
  name_ar        text not null,
  name_en        text not null,
  flag_emoji     text,
  players_count  integer not null default 0,
  matches_count  integer not null default 0,
  team_rating    integer not null default 0,    -- متوسط تقييم المنتخب
  rank           integer,
  is_qualified   boolean not null default false,-- ٥٠ لاعبًا و٥٠٠ مباراة
  updated_at     timestamptz not null default now()
);

create table if not exists public.regions (
  code          text primary key,               -- RUH, JED ...
  country_code  text not null references public.countries(code) on delete cascade,
  name_ar       text not null,
  name_en       text not null,
  players_count integer not null default 0,
  team_rating   integer not null default 0,
  rank          integer,
  is_qualified  boolean not null default false,
  updated_at    timestamptz not null default now()
);

create index if not exists regions_country_idx on public.regions (country_code);

-- ------------------------------------------------------------
-- ٥ · الأسئلة
-- ------------------------------------------------------------
create table if not exists public.questions (
  id                 uuid primary key default gen_random_uuid(),
  lang               text not null,
  scope              text not null check (scope in ('neutral','local')),
  country_code       text references public.countries(code) on delete set null,
  category           text not null check (category in
                       ('science','geography','history','math','sports','arts','general')),
  difficulty         smallint not null default 2 check (difficulty between 1 and 3),
  text               text not null,
  options            jsonb not null,            -- ["أ","ب","ج","د"]
  correct_index      smallint not null check (correct_index between 0 and 3),
  source_question_id uuid references public.questions(id) on delete set null,
  translatable       boolean not null default true,  -- false لأسئلة التهجئة والتلاعب اللفظي
  status             text not null default 'draft'
                       check (status in ('draft','review','active','retired')),
  times_served       integer not null default 0,
  times_correct      integer not null default 0,
  created_at         timestamptz not null default now(),
  constraint questions_local_needs_country
    check (scope <> 'local' or country_code is not null),
  constraint questions_options_count
    check (jsonb_array_length(options) = 4)
);

create index if not exists questions_pick_idx
  on public.questions (lang, scope, difficulty, status)
  where status = 'active';

create index if not exists questions_local_idx
  on public.questions (country_code, lang, status)
  where scope = 'local';

create table if not exists public.question_seen (
  user_id     uuid not null references public.profiles(id) on delete cascade,
  question_id uuid not null references public.questions(id) on delete cascade,
  seen_at     timestamptz not null default now(),
  primary key (user_id, question_id)
);

-- ------------------------------------------------------------
-- ٦ · المباريات
-- ------------------------------------------------------------
create table if not exists public.match_queue (
  user_id      uuid primary key references public.profiles(id) on delete cascade,
  lang         text not null,
  country_code text,
  rating       integer not null default 1000,
  created_at   timestamptz not null default now()
);

create index if not exists match_queue_wait_idx on public.match_queue (lang, created_at);

create table if not exists public.ghost_runs (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.profiles(id) on delete cascade,
  lang         text not null,
  question_ids uuid[] not null,
  answers      jsonb  not null,                 -- [{"q":..,"choice":..,"correct":true,"ms":3120}, ...]
  correct_count smallint not null,
  total_ms     integer not null,
  rating       integer not null,
  created_at   timestamptz not null default now()
);

create index if not exists ghost_runs_pick_idx on public.ghost_runs (lang, rating, created_at desc);

create table if not exists public.matches (
  id                 uuid primary key default gen_random_uuid(),
  player_a           uuid not null references public.profiles(id) on delete cascade,
  player_b           uuid references public.profiles(id) on delete set null,
  ghost_run_id       uuid references public.ghost_runs(id) on delete set null,
  lang               text not null,
  scope              text not null check (scope in ('neutral','local')),
  question_ids       uuid[] not null,
  created_at         timestamptz not null default now(),
  deadline_at        timestamptz not null default (now() + interval '120 seconds'),
  status             text not null default 'playing'
                       check (status in ('playing','finished','expired')),
  winner_id          uuid references public.profiles(id) on delete set null,
  is_draw            boolean not null default false,
  correct_a          smallint,
  correct_b          smallint,
  total_ms_a         integer,
  total_ms_b         integer,
  delta_a            integer,
  delta_b            integer,
  counts_for_country boolean not null default true,
  constraint matches_opponent_present
    check (player_b is not null or ghost_run_id is not null)
);

create index if not exists matches_player_a_idx on public.matches (player_a, created_at desc);
create index if not exists matches_player_b_idx on public.matches (player_b, created_at desc);
create index if not exists matches_open_idx     on public.matches (status, deadline_at)
  where status = 'playing';

-- منع تكرار المواجهة بين نفس الطرفين لحساب تناقص المكسب
create index if not exists matches_pair_idx
  on public.matches (player_a, player_b, created_at desc)
  where player_b is not null;

create table if not exists public.match_answers (
  match_id     uuid not null references public.matches(id) on delete cascade,
  user_id      uuid not null references public.profiles(id) on delete cascade,
  question_id  uuid not null references public.questions(id) on delete cascade,
  position     smallint not null check (position between 1 and 5),
  chosen_index smallint check (chosen_index between 0 and 3),
  sent_at      timestamptz not null,            -- ختم الخادم عند الإرسال
  answered_at  timestamptz,                     -- ختم الخادم عند الاستلام
  ms           integer,                         -- محسوب في الخادم لا في الجهاز
  is_correct   boolean,
  primary key (match_id, user_id, position)
);

-- ------------------------------------------------------------
-- ٧ · المنتخبات
-- ------------------------------------------------------------
create table if not exists public.national_team (
  country_code text not null references public.countries(code) on delete cascade,
  user_id      uuid not null references public.profiles(id) on delete cascade,
  slot         smallint not null check (slot between 1 and 20),  -- 1..11 أساسي، 12..20 احتياط
  is_captain   boolean not null default false,
  rating       integer not null,
  computed_at  timestamptz not null default now(),
  primary key (country_code, user_id)
);

create unique index if not exists national_team_slot_idx
  on public.national_team (country_code, slot);

create table if not exists public.national_matches (
  id           uuid primary key default gen_random_uuid(),
  kind         text not null check (kind in ('country','region')),
  side_a       text not null,
  side_b       text not null,
  scheduled_at timestamptz not null,
  status       text not null default 'scheduled'
                 check (status in ('scheduled','live','finished','cancelled')),
  score_a      smallint not null default 0,
  score_b      smallint not null default 0,
  created_at   timestamptz not null default now()
);

create index if not exists national_matches_upcoming_idx
  on public.national_matches (scheduled_at)
  where status in ('scheduled','live');

-- ------------------------------------------------------------
-- ٨ · الترجمة والواجهة
-- ------------------------------------------------------------
create table if not exists public.post_translations (
  post_id    uuid not null references public.posts(id) on delete cascade,
  lang       text not null,
  text       text not null,
  from_lang  text,
  created_at timestamptz not null default now(),
  primary key (post_id, lang)
);

create table if not exists public.ui_strings (
  key  text not null,
  lang text not null,
  text text not null,
  primary key (key, lang)
);

-- ------------------------------------------------------------
-- ٩ · إعادة بناء posts_feed (بلا الموجة وبلا نقاط الرتب)
-- ------------------------------------------------------------
create view public.posts_feed as
select
  p.id,
  p.author_id,
  p.body,
  p.media_url,
  p.media_type,
  p.lang,
  p.reply_to,
  p.reshare_of,
  p.created_at,
  a.handle,
  a.name          as author_name,
  a.avatar_url,
  a.verified,
  a.country_code  as author_country,
  a.rating        as author_rating,
  (exists (select 1 from public.national_team nt
            where nt.user_id = a.id and nt.slot <= 11))      as author_in_team,
  (exists (select 1 from public.national_team nt
            where nt.user_id = a.id and nt.is_captain))      as author_is_captain,
  (select count(*) from public.likes l
     where l.post_id = coalesce(p.reshare_of, p.id))         as like_count,
  (select count(*) from public.posts r
     where r.reshare_of = coalesce(p.reshare_of, p.id))      as reshare_count,
  (select count(*) from public.posts c
     where c.reply_to = coalesce(p.reshare_of, p.id))        as reply_count,
  (select count(*) from public.post_views v
     where v.post_id = coalesce(p.reshare_of, p.id))         as view_count,
  (exists (select 1 from public.likes l
     where l.post_id = coalesce(p.reshare_of, p.id)
       and l.user_id = auth.uid()))                          as liked_by_me,
  (exists (select 1 from public.posts r
     where r.reshare_of = coalesce(p.reshare_of, p.id)
       and r.author_id = auth.uid()))                        as reshared_by_me,
  o.body          as original_body,
  o.media_url     as original_media_url,
  o.media_type    as original_media_type,
  o.lang          as original_lang,
  o.created_at    as original_created_at,
  oa.handle       as original_handle,
  oa.name         as original_author_name,
  oa.avatar_url   as original_avatar_url,
  oa.verified     as original_verified,
  oa.id           as original_author_id
from public.posts p
  join public.profiles a      on a.id  = p.author_id
  left join public.posts o    on o.id  = p.reshare_of
  left join public.profiles oa on oa.id = o.author_id
where not exists (
  select 1 from public.blocks b
  where (b.blocker_id = auth.uid() and b.blocked_id = p.author_id)
     or (b.blocked_id = auth.uid() and b.blocker_id = p.author_id)
);

-- ------------------------------------------------------------
-- ١٠ · أمن الصفوف (RLS)
--
-- القاعدة: كل ما يخص المباراة لا يُقرأ ولا يُكتب من الجهاز مباشرة.
-- الوصول الوحيد عبر دوال SECURITY DEFINER تُضاف في M2.
-- وبذلك لا يصل correct_index ولا أزمنة الخادم إلى العميل أبدًا.
-- ------------------------------------------------------------
alter table public.questions         enable row level security;
alter table public.question_seen     enable row level security;
alter table public.match_queue       enable row level security;
alter table public.matches           enable row level security;
alter table public.match_answers     enable row level security;
alter table public.ghost_runs        enable row level security;
alter table public.countries         enable row level security;
alter table public.regions           enable row level security;
alter table public.national_team     enable row level security;
alter table public.national_matches  enable row level security;
alter table public.post_translations enable row level security;
alter table public.ui_strings        enable row level security;

-- questions / question_seen / ghost_runs / match_queue / match_answers:
-- بلا أي سياسة = ممنوع تمامًا من العميل. الدوال وحدها تصل إليها.

-- المباريات: يقرأ المستخدم مبارياته فقط، ولا يكتب شيئًا
drop policy if exists matches_select_own on public.matches;
create policy matches_select_own on public.matches
  for select to authenticated
  using (player_a = auth.uid() or player_b = auth.uid());

-- الترتيب والمنتخبات والواجهة: قراءة عامة
drop policy if exists countries_read on public.countries;
create policy countries_read on public.countries
  for select to anon, authenticated using (true);

drop policy if exists regions_read on public.regions;
create policy regions_read on public.regions
  for select to anon, authenticated using (true);

drop policy if exists national_team_read on public.national_team;
create policy national_team_read on public.national_team
  for select to anon, authenticated using (true);

drop policy if exists national_matches_read on public.national_matches;
create policy national_matches_read on public.national_matches
  for select to anon, authenticated using (true);

drop policy if exists ui_strings_read on public.ui_strings;
create policy ui_strings_read on public.ui_strings
  for select to anon, authenticated using (true);

-- الترجمات: قراءة عامة، والكتابة عبر دالة الترجمة فقط
drop policy if exists post_translations_read on public.post_translations;
create policy post_translations_read on public.post_translations
  for select to anon, authenticated using (true);

commit;

-- ============================================================
-- ملاحظات
--
-- · جدول reports موجود مسبقًا (target_type / target_id) ويكفي للإبلاغ — لم يُمَس.
-- · جدول blocks موجود ويُستخدم كما هو للحظر.
-- · app_config موجود وسيحمل إعدادات التشغيل (مدة المباراة، عتبات التأهل...).
-- · الحاويتان battle-media و dispute-evidence تُحذفان يدويًا من Storage.
-- · البث الحي: يُلغى من posts و likes، ويبقى على messages،
--   ويُضاف لاحقًا على national_matches فقط.
-- · بعد هذه الهجرة يتعطل كود التطبيق المرتبط بالنزال والرتب — وهذا مقصود،
--   ويُعاد بناؤه في M2.
-- ============================================================

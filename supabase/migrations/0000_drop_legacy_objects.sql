-- ============================================================
-- M1 (الجزء الأول) — حذف مشغّلات ودوال النظام القديم
--
-- يُنفَّذ قبل 0001، لأن عمود battle_points كان مرتبطًا بمشغّل
-- فمنع حذفه. ومعه حُذفت كل دوال النزال والرتب والموجة والغنيمة.
--
-- ⚠️ دوال لوحة التحكم الثلاث حُذفت أيضًا لأنها تقرأ من جداول النزال،
--    وتُعاد بناؤها في M3.
-- ============================================================

begin;

drop trigger if exists profiles_points_watch on public.profiles;

-- الرتب والنقاط
drop function if exists public.on_points_changed()                          cascade;
drop function if exists public.rank_of(integer)                             cascade;
drop function if exists public.ranked_feed(integer)                         cascade;

-- النزال والتصويت
drop function if exists public.accept_battle(uuid)                          cascade;
drop function if exists public.change_vote(uuid, text)                      cascade;
drop function if exists public.voters_count(uuid)                           cascade;
drop function if exists public.finish_due_battles()                         cascade;
drop function if exists public.on_battle_notify()                           cascade;
drop function if exists public.on_battle_vote()                             cascade;
drop function if exists public.check_post_battle_lock()                     cascade;
drop function if exists public.post_can_be_challenged(uuid)                 cascade;

-- التحكيم والغنيمة والموجة
drop function if exists public.on_dispute_opened()                          cascade;
drop function if exists public.confirm_transfer(uuid)                       cascade;
drop function if exists public.publish_with_spoils(uuid[], text, text, text) cascade;
drop function if exists public.publish_with_wave(uuid, text, text, text)     cascade;

-- لوحة التحكم (تُعاد في M3)
drop function if exists public.admin_battles(text)                          cascade;
drop function if exists public.admin_stats()                                cascade;
drop function if exists public.admin_users(text, text, integer, integer)    cascade;

commit;

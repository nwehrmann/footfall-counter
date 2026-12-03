-- ILC MVP final data clean-up, part 2 of 2: the changes that wait for a teammate's confirmation.
-- Run AFTER migration-7-cleanup.sql, and only once Lester, Rishi and Kerem have answered.
-- Supabase → SQL Editor → New query → paste → edit the 3 answers below → Run.
-- No tap rows are deleted: the 12:03 BSL taps are moved (merge) or kept and flagged (exclude).
-- It stops without changing anything if it was already run or a record is not where expected.

begin;

-- ======================= ANSWERS: edit these 3 lines before running ==========================
create temp table answers on commit drop as select
  'merge'::text     as bsl,          -- Lester: 'merge' (default: tail taps belong to 11:30) or 'exclude' (tail was unrelated)
  'unrelated session (Lester)'::text as bsl_reason,  -- used only for 'exclude': write Lester's reason here
  true::boolean     as rishi_ok,     -- Rishi confirmed he stopped counting at his last tap (14:29, 14:56)
  null::integer     as q10_people;   -- Kerem: his queue count for Q10 Pret Strand, or null to delete Q10
-- ==============================================================================================

do $$ begin
  if not exists (select 1 from public.corrections where batch = 'cleanup-1') then
    raise exception 'Run migration-7-cleanup.sql first. Nothing changed.';
  end if;
  if exists (select 1 from public.corrections where batch = 'cleanup-2') then
    raise exception 'Part 2 has already been run (corrections batch cleanup-2 exists). Nothing changed.';
  end if;
  if (select bsl from answers) not in ('merge', 'exclude') then raise exception 'bsl must be merge or exclude'; end if;
end $$;

create or replace function pg_temp.fix(p_record text, p_field text, p_old text, p_new text, p_reason text, p_by text)
returns void language sql as $$
  insert into public.corrections (batch, record, field, old_value, new_value, reason, confirmed_by)
  values ('cleanup-2', p_record, p_field, p_old, p_new, p_reason, p_by);
$$;
create or replace function pg_temp.addnote(p_old text, p_add text) returns text language sql as $$
  select case when coalesce(btrim(p_old), '') = '' then p_add else p_old || '; ' || p_add end;
$$;

-- ---------------------------------------------------------------- A1. BSL latte sign test, 12:03 session
do $$
declare
  main_id constant uuid := 'd1f2528b-d582-4546-b3cc-7ae0632e1d92';   -- 2026-11-27 11:30–11:55, Lester
  tail_id constant uuid := '32f741d4-9bb5-4f51-91e4-98c6656363db';   -- 2026-11-27 12:03–12:33, Lester
  m public.exp_sessions; t public.exp_sessions; n int; lo timestamptz; hi timestamptz;
  mode text; why text;
  note_merge constant text := 'Merged tail taps from 12:03 session. 2 chose B and tried to sign, but only 1 ''stopped'' tap was recorded: one stop tap was probably missed.';
begin
  select bsl, bsl_reason into mode, why from answers;
  select * into m from public.exp_sessions where id = main_id;
  select * into t from public.exp_sessions where id = tail_id;
  if m.id is null or t.id is null then raise exception 'BSL sessions not found. Nothing changed.'; end if;
  select count(*), min(at), max(at) into n, lo, hi from public.exp_taps where session_id = tail_id;
  if n <> 5 or lo < '2026-11-27 12:03:15+00' or hi > '2026-11-27 12:04:04+00' then
    raise exception 'The 12:03 session no longer holds exactly the 5 taps from 12:03:15–12:04:03 (found % between % and %). Nothing changed.', n, lo, hi;
  end if;

  if mode = 'merge' then
    update public.exp_taps set session_id = main_id where session_id = tail_id;     -- moved, not deleted
    perform pg_temp.fix('BSL session 2026-11-27 12:03 Lester', 'Tap rows (5)', 'session 12:03', 'session 11:30',
      'Late taps from the 11:30 session (12:03:15–12:04:03); raw taps kept, re-assigned', 'Nathan');
    update public.exp_sessions set end_time = '11:56', notes = pg_temp.addnote(notes, note_merge), locked = true where id = main_id;
    perform pg_temp.fix('BSL session 2026-11-27 11:30 Lester', 'End', m.end_time, '11:56', 'Counted minutes 25 → 26 after merging the tail taps', 'Nathan');
    perform pg_temp.fix('BSL session 2026-11-27 11:30 Lester', 'Notes', m.notes, pg_temp.addnote(m.notes, note_merge), 'Merge explained on record', 'Nathan');
    if not m.locked then perform pg_temp.fix('BSL session 2026-11-27 11:30 Lester', 'Locked', 'false', 'true', 'Locked after clean-up', 'Nathan'); end if;
    delete from public.exp_sessions where id = tail_id and not exists (select 1 from public.exp_taps where session_id = tail_id);
    if found is false then raise exception 'Could not remove the empty 12:03 session. Nothing changed.'; end if;
    perform pg_temp.fix('BSL session 2026-11-27 12:03 Lester', 'Session', '12:03–12:33, 5 taps, unlocked', 'Removed (empty after merge)',
      'Logged as 30 min but only held 1 minute of late taps from the 11:30 session', 'Nathan');
  else
    update public.exp_sessions set excluded = true, locked = true,
           notes = pg_temp.addnote(notes, 'Excluded from results: ' || why) where id = tail_id;
    perform pg_temp.fix('BSL session 2026-11-27 12:03 Lester', 'Excluded', 'false', 'true', 'Excluded from results: ' || why, 'Nathan');
    perform pg_temp.fix('BSL session 2026-11-27 12:03 Lester', 'Notes', t.notes, pg_temp.addnote(t.notes, 'Excluded from results: ' || why), 'Exclusion explained on record', 'Nathan');
    perform pg_temp.fix('BSL session 2026-11-27 12:03 Lester', 'Locked', t.locked::text, 'true', 'Locked after clean-up', 'Nathan');
  end if;
end $$;

-- ---------------------------------------------------------------- A3. Rishi's slot lengths
do $$
declare s public.slots; v record; last_tap text;
begin
  if not (select rishi_ok from answers) then raise notice 'Rishi not confirmed yet: slot ends left unchanged.'; return; end if;
  for v in select * from (values ('14:07', '14:29', 22), ('14:33', '14:56', 23)) as x(st, en, mi) loop
    select * into s from public.slots where slot_date = '2026-12-02' and left(start_time, 5) = v.st and observer = 'Rishi';
    if s.id is null then raise exception 'Rishi slot % not found. Nothing changed.', v.st; end if;
    select to_char(max(at) at time zone 'Europe/London', 'HH24:MI') into last_tap from public.taps where slot_id = s.id;
    if last_tap is distinct from v.en then raise exception 'Rishi slot % last tap is %, expected %. Nothing changed.', v.st, last_tap, v.en; end if;
    update public.slots set end_time = v.en, place = pg_temp.addnote(place, 'Counting stopped at last tap') where id = s.id;
    perform pg_temp.fix('Footfall slot 2026-12-02 ' || v.st || ' Rishi', 'End', s.end_time, v.en || ' (' || v.mi || ' min)',
      'Counting stopped at last tap (' || v.en || '); 30 min was the default length', 'Nathan');
    perform pg_temp.fix('Footfall slot 2026-12-02 ' || v.st || ' Rishi', 'Notes', s.place, pg_temp.addnote(s.place, 'Counting stopped at last tap'), 'Correction noted on record', 'Nathan');
  end loop;
end $$;

-- ---------------------------------------------------------------- A5. Q10 Pret Strand (no queue count)
do $$
declare o public.queue_obs; p int;
begin
  select q10_people into p from answers;
  select * into o from public.queue_obs where code = 'Q10';
  if o.id is null then raise exception 'Q10 not found. Nothing changed.'; end if;
  if o.people is not null then raise exception 'Q10 already has a count (%). Nothing changed.', o.people; end if;
  if p is null then
    delete from public.queue_obs where id = o.id;
    perform pg_temp.fix('Queue Q10 (C10 Pret Strand, Kerem, 2026-11-26)', 'Observation', 'no queue count; ' || coalesce(o.notes, ''), 'Deleted',
      'Empty observation with no count; Kerem has no figure for it', 'Nathan');
  else
    update public.queue_obs set people = p, notes = pg_temp.addnote(notes, 'Count added from Kerem') where id = o.id;
    perform pg_temp.fix('Queue Q10', 'People queuing', null, p::text, 'Count supplied by Kerem after the MVP', 'Nathan');
    perform pg_temp.fix('Queue Q10', 'Notes', o.notes, pg_temp.addnote(o.notes, 'Count added from Kerem'), 'Correction noted on record', 'Nathan');
  end if;
end $$;

commit;

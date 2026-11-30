-- 30 Nov 2026, owner: after the first night, each guest gets their own link
-- to say how the night left them feeling. One answer per booking, which they
-- can change. share_ok is their permission to quote it with their first name.
-- Guests who have not yet asked to hear about future events are offered that
-- here too (Darren, 30 Nov 2026); ticking it sets their consent, and the
-- mailing list trigger (0008) adds them. Leaving it unticked changes nothing.

alter table bookings add column if not exists feedback_token text unique;
alter table bookings alter column feedback_token set default emerge_token();
update bookings set feedback_token = emerge_token() where feedback_token is null;

create table if not exists feedback (
  id          uuid primary key default gen_random_uuid(),
  event_id    text not null references events(id),
  booking_id  uuid not null unique references bookings(id),
  guest_id    uuid not null references guests(id),
  message     text not null check (char_length(message) between 1 and 2000),
  share_ok    boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

alter table feedback enable row level security;
revoke all on table feedback from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on table feedback from anon, authenticated;
  end if;
end $$;

create or replace function emerge_save_feedback(
  p_token text, p_message text, p_share boolean, p_updates boolean default false, p_now timestamptz default now()
) returns jsonb language plpgsql volatile as $$
declare b bookings; v_msg text := btrim(coalesce(p_message, ''));
begin
  select * into b from bookings where feedback_token = p_token and status = 'confirmed';
  if not found or coalesce(p_token, '') = '' then return jsonb_build_object('result', 'invalid'); end if;
  if v_msg = '' then return jsonb_build_object('result', 'empty'); end if;
  insert into feedback (event_id, booking_id, guest_id, message, share_ok, created_at, updated_at)
  values (b.event_id, b.id, b.guest_id, left(v_msg, 2000), coalesce(p_share, false), p_now, p_now)
  on conflict (booking_id) do update
    set message = excluded.message, share_ok = excluded.share_ok, updated_at = p_now;
  if coalesce(p_updates, false) then
    update guests set marketing_consent = true, marketing_consent_at = p_now
     where id = b.guest_id and not marketing_consent and anonymised_at is null;
  end if;
  return jsonb_build_object('result', 'saved');
end $$;

-- Erasure takes the feedback with it.
create or replace function emerge_anonymise_guest(p_guest uuid, p_now timestamptz default now())
returns boolean language plpgsql volatile as $$
declare g guests;
begin
  select * into g from guests where id = p_guest for update;
  if not found then return false; end if;
  update guests set name = 'Removed guest', email = 'removed-' || id || '@invalid',
         marketing_consent = false, marketing_consent_at = null, age_confirmed_at = null,
         unsubscribe_token = emerge_token(), anonymised_at = p_now
   where id = p_guest;
  update email_log set to_email = 'removed@invalid', payload = '{}'::jsonb,
         status = case when status in ('queued','failed','sending') then 'dead' else status end
   where guest_id = p_guest or to_email = g.email;
  update transfers set to_name = 'Removed guest', to_email = 'removed@invalid'
   where to_email = g.email and event_id = g.event_id;
  delete from feedback where guest_id = p_guest;
  return true;
end $$;

revoke all on function emerge_save_feedback(text, text, boolean, boolean, timestamptz) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function emerge_save_feedback(text, text, boolean, boolean, timestamptz) from anon, authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function emerge_save_feedback(text, text, boolean, boolean, timestamptz) to service_role;
  end if;
end $$;

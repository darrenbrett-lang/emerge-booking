-- 30 Nov 2026, owner (applied live with 0007 the same day): two kinds of email, and the database knows which is which.
--   transactional  one to one, about something the person did (booked, joined
--                  a waiting list, passed a place on). Only ever to that person.
--   marketing      to an audience: everyone booked for the event plus everyone
--                  subscribed to the mailing list (people added by hand, like
--                  Ben Marlow, get these and never the transactional ones).
-- Every email in email_log must be one of these kinds, so a new email cannot
-- go out unclassified.

create table if not exists email_kinds (
  kind      text primary key,
  category  text not null check (category in ('transactional', 'marketing')),
  note      text not null
);

alter table email_kinds enable row level security;
revoke all on table email_kinds from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on table email_kinds from anon, authenticated;
  end if;
end $$;

insert into email_kinds (kind, category, note) values
  ('confirmation',      'transactional', 'You’re in: booking confirmed'),
  ('waitlist_joined',   'transactional', 'You’re on the waiting list'),
  ('waitlist_offer',    'transactional', 'A place has opened up for you'),
  ('offer_expired',     'transactional', 'Your waiting-list offer has ended'),
  ('transfer_offer',    'transactional', 'Someone is passing their place to you'),
  ('transfer_complete', 'transactional', 'Your place has been passed on'),
  ('transfer_lapsed',   'transactional', 'Your transfer lapsed; your place stands'),
  ('tonight',           'marketing',     'Day-of welcome and directions'),
  ('tonight_plain',     'marketing',     'Day-of welcome, plain-text version'),
  ('thanks',            'marketing',     'Thank you after the event')
on conflict (kind) do update set category = excluded.category, note = excluded.note;

alter table email_log drop constraint if exists email_log_kind_fkey;
alter table email_log add constraint email_log_kind_fkey foreign key (kind) references email_kinds(kind);

-- Who a marketing email for an event goes to: everyone confirmed for the
-- event, plus everyone subscribed to the mailing list, once per address.
-- A guest's booking wins, so they get their own links (feedback and so on).
create or replace function emerge_marketing_audience(p_event text)
returns table (email text, name text, guest_id uuid, booking_id uuid, feedback_token text)
language sql stable as $$
  select distinct on (x.email) x.email, x.name, x.guest_id, x.booking_id, x.feedback_token
    from (
      select lower(g.email) as email, g.name, g.id as guest_id, b.id as booking_id, b.feedback_token, 0 as rank
        from bookings b join guests g on g.id = b.guest_id
       where b.event_id = p_event and b.status = 'confirmed' and g.anonymised_at is null
      union all
      select m.email, m.name, null, null, null, 1
        from mailing_list m
       where m.unsubscribed_at is null
    ) x
   order by x.email, x.rank;
$$;

-- One unsubscribe page for both kinds of token: a guest's, or a mailing list
-- entry's (for people who never booked).
create or replace function emerge_unsubscribe(p_token text, p_now timestamptz default now())
returns boolean language plpgsql volatile as $$
declare hit boolean := false;
begin
  update guests set marketing_consent = false, marketing_consent_at = null where unsubscribe_token = p_token;
  hit := found;
  update mailing_list set unsubscribed_at = p_now where unsubscribe_token = p_token and unsubscribed_at is null;
  return hit or found;
end $$;

do $$
declare f text;
begin
  foreach f in array array['emerge_marketing_audience(text)', 'emerge_unsubscribe(text, timestamptz)'] loop
    execute format('revoke all on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then
      execute format('revoke all on function %s from anon, authenticated', f);
    end if;
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant execute on function %s to service_role', f);
    end if;
  end loop;
end $$;

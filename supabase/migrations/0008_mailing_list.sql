-- 30 Nov 2026, owner: one Emerge mailing list that fills itself. Anyone who
-- ticks "tell me about future events" when they book or join a waiting list
-- is added; unsubscribing or erasure takes them off. People can also be added
-- by hand (source 'added'), as Darren and Susi are below.

create table if not exists mailing_list (
  id                 uuid primary key default gen_random_uuid(),
  email              text not null unique check (email = lower(email)),
  name               text not null,
  source             text not null check (source in ('guest', 'added')),
  first_event_id     text references events(id),
  consent_at         timestamptz not null,
  unsubscribed_at    timestamptz,
  unsubscribe_token  text not null unique default emerge_token(),
  created_at         timestamptz not null default now()
);

alter table mailing_list enable row level security;
revoke all on table mailing_list from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on table mailing_list from anon, authenticated;
  end if;
end $$;

create or replace function emerge_sync_mailing_list() returns trigger
language plpgsql as $$
begin
  -- Erasure: off the list entirely.
  if tg_op = 'UPDATE' and new.anonymised_at is not null and old.anonymised_at is null then
    delete from mailing_list where email = lower(old.email);
    return new;
  end if;
  if new.marketing_consent and new.anonymised_at is null then
    insert into mailing_list (email, name, source, first_event_id, consent_at)
    values (lower(new.email), new.name, 'guest', new.event_id, coalesce(new.marketing_consent_at, now()))
    on conflict (email) do update
      set consent_at = excluded.consent_at, unsubscribed_at = null
      where mailing_list.unsubscribed_at is not null;
  elsif tg_op = 'UPDATE' and old.marketing_consent and not new.marketing_consent then
    update mailing_list set unsubscribed_at = now()
     where email = lower(old.email) and unsubscribed_at is null;
  end if;
  return new;
end $$;

drop trigger if exists guests_mailing_list on guests;
create trigger guests_mailing_list
  after insert or update of marketing_consent, anonymised_at on guests
  for each row execute function emerge_sync_mailing_list();

revoke all on function emerge_sync_mailing_list() from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function emerge_sync_mailing_list() from anon, authenticated;
  end if;
end $$;

-- Everyone who has already opted in.
insert into mailing_list (email, name, source, first_event_id, consent_at)
select distinct on (lower(email)) lower(email), name, 'guest', event_id, coalesce(marketing_consent_at, created_at)
  from guests
 where marketing_consent and anonymised_at is null
 order by lower(email), created_at
on conflict (email) do nothing;

-- Added by hand (Darren, 30 Nov 2026).
insert into mailing_list (email, name, source, consent_at) values
  ('darren@dabhands.delivery', 'Darren Brett', 'added', now()),
  ('ss.guette@gmail.com', 'Susi Guette', 'added', now())
on conflict (email) do nothing;

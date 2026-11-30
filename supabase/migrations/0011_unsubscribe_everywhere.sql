-- 30 Nov 2026, owner: every marketing email carries an unsubscribe link, and
-- one click stops all Emerge marketing to that address: the guest's consent
-- and the mailing list entry, whichever token was used.
create or replace function emerge_unsubscribe(p_token text, p_now timestamptz default now())
returns boolean language plpgsql volatile as $$
declare v_email text;
begin
  select lower(email) into v_email from guests where unsubscribe_token = p_token;
  if v_email is null then
    select email into v_email from mailing_list where unsubscribe_token = p_token;
  end if;
  if v_email is null then return false; end if;
  update guests set marketing_consent = false, marketing_consent_at = null
   where lower(email) = v_email and marketing_consent;
  update mailing_list set unsubscribed_at = p_now
   where email = v_email and unsubscribed_at is null;
  return true;
end $$;

revoke all on function emerge_unsubscribe(text, timestamptz) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke all on function emerge_unsubscribe(text, timestamptz) from anon, authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function emerge_unsubscribe(text, timestamptz) to service_role;
  end if;
end $$;

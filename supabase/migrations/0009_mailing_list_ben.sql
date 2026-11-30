-- 30 Nov 2026, owner: Ben Marlow (BEN&JACK STUDIO) gets Emerge's marketing
-- emails, before and after each event, but no transactional ones. Applied live.
insert into mailing_list (email, name, source, consent_at)
values ('ben@benandjackstudio.com', 'Ben Marlow', 'added', now())
on conflict (email) do update set unsubscribed_at = null;

-- =====================================================================================
--  IL TEMPIO DEI DUELLI — Migrazione 058: notifiche delle sfide per la nuova app
--  Ogni passo di una sfida avvisa chi deve fare qualcosa (campanella nell'app + notifica push sul telefono, se attivata):
--    ⚔️ nuova sfida               → a chi è stato sfidato (con il messaggio, se c'è)
--    ✅ sfida accettata / ❌ rifiutata → a chi ha lanciato la sfida
--    📝 risultato da confermare    → all'altro giocatore, quando uno dei due invia il risultato
--    🏆 risultato confermato       → a tutti e due, con vittoria/sconfitta e variazione di Elo
--    🚫 sfida annullata            → all'altro giocatore (non a chi l'ha annullata)
--    ⌛ sfida scaduta              → a chi l'aveva lanciata
--  Tutti i link portano alla nuova app (index.html#/sfide), anche quelli delle correzioni fatte dall'amministratore.
--  Le notifiche si spengono come prima con la preferenza «Ladder» (notif_set_prefs) o con l'impostazione notifications_enabled.
--  Le push richiedono la Edge Function send-push e il Database Webhook già descritti nel README (sezione «Notifiche push»).
--  Non tocca dati esistenti. Si può rieseguire. Annulla con black-market-notifiche-sfide-down.sql
--  Da eseguire DOPO la 057.
-- =====================================================================================
begin;

-- tipi di notifica: si aggiungono quelli nuovi a quelli già ammessi (qualunque migrazione li abbia introdotti)
do $$
declare d text; ks text[];
begin
  select pg_get_constraintdef(oid) into d from pg_constraint where conname = 'notifications_kind_check' and conrelid = 'public.notifications'::regclass;
  -- legge i nomi sia dal formato «IN ('a','b')» sia da «= ANY ('{a,b}')» (quello che lascia questa migrazione): così si può rieseguire
  select array_agg(distinct m[1]) into ks from regexp_matches(coalesce(d, ''), '([a-z][a-z_]+)', 'g') m where m[1] not in ('check','kind','any','array','text');
  ks := array(select distinct k from unnest(coalesce(ks, '{}') || array['ladder_challenge','ladder_accepted','ladder_declined','ladder_reported','ladder_result','ladder_cancelled','ladder_expired','test']
                                    || coalesce((select array_agg(distinct kind) from public.notifications), '{}')) k order by 1);
  alter table public.notifications drop constraint if exists notifications_kind_check;
  execute format('alter table public.notifications add constraint notifications_kind_check check (kind = any (%L::text[]))', ks);
end $$;

-- invio: preferenze come prima; i link della Ladder portano alla nuova app
create or replace function public._notify(p_user uuid, p_kind text, p_title text, p_body text, p_url text, p_ref_type text, p_ref uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_ok boolean; u text := p_url;
begin
  if coalesce(public._setting('notifications_enabled'), 1) <> 1 then return; end if;
  select case when p_kind = 'bounty_received' then coalesce(bounty, true)
              when p_kind like 'ladder\_%' then coalesce(ladder, true)
              else coalesce(hunt, true) end
    into v_ok from public.notification_prefs where user_id = p_user;
  if not found then v_ok := true; end if;                                              -- nessuna preferenza salvata = tutto acceso
  if not v_ok then return; end if;
  if u is null or u like 'black-market.html#/ladder%' or u like 'black-market.html#/notifiche%' or u like 'black-market.html#/sfid%' then u := 'index.html#/sfide'; end if;
  insert into public.notifications (user_id, kind, title, body, url, ref_type, ref_id) values (p_user, p_kind, left(p_title, 120), left(p_body, 400), u, p_ref_type, p_ref)
    on conflict (user_id, kind, ref_id) do nothing;
end $$;

-- il trigger delle sfide: un avviso per ogni passo
create or replace function public._trg_notify_ladder() returns trigger language plpgsql security definer set search_path = public as $$
declare c text; o text; actor uuid := auth.uid(); other uuid; sc text; d integer; e integer; me uuid; res text;
begin
  begin
    select nickname into c from public.profiles where id = new.challenger_id;
    select nickname into o from public.profiles where id = new.opponent_id;
    c := coalesce(c, 'Un duellante'); o := coalesce(o, 'Il duellante');
    if tg_op = 'INSERT' then
      if new.status = 'pending' then
        perform public._notify(new.opponent_id, 'ladder_challenge', '⚔️ ' || c || ' ti ha sfidato',
          format('Sfida in Ladder (%s).', new.format) || case when new.message is not null then ' «' || new.message || '»' else '' end || ' Accetta o rifiuta nell''app.',
          'index.html#/sfide', 'ladder_match', new.id);
      end if;
    elsif new.status is distinct from old.status then
      if old.status = 'pending' and new.status = 'accepted' then
        perform public._notify(new.challenger_id, 'ladder_accepted', '✅ ' || o || ' ha accettato la sfida',
          format('Sfida %s: giocate al meglio di 3, poi inserite il risultato.', new.format), 'index.html#/sfide', 'ladder_match', new.id);
      elsif old.status = 'pending' and new.status = 'declined' then
        perform public._notify(new.challenger_id, 'ladder_declined', '❌ ' || o || ' ha rifiutato la sfida',
          format('La sfida %s non si giocherà.', new.format), 'index.html#/sfide', 'ladder_match', new.id);
      elsif new.status = 'reported' then
        other := case when new.reported_by = new.challenger_id then new.opponent_id else new.challenger_id end;
        sc := case when other = new.challenger_id then new.reported_score else reverse(new.reported_score) end;   -- punteggio visto da chi riceve
        res := case when new.reported_result = 'draw' then 'pareggio 1-1'
                    when (new.reported_result = 'challenger') = (other = new.challenger_id) then 'hai vinto ' || sc
                    else 'hai perso ' || sc end;
        perform public._notify(other, 'ladder_reported', '📝 Risultato da confermare',
          format('%s ha inviato il risultato: %s. Confermalo o contestalo nell''app.', case when other = new.challenger_id then o else c end, res),
          'index.html#/sfide', 'ladder_match', new.id);
      elsif new.status = 'closed' then
        foreach me in array array[new.challenger_id, new.opponent_id] loop
          d := case when me = new.challenger_id then new.elo_challenger_delta else new.elo_opponent_delta end;
          e := case when me = new.challenger_id then new.elo_challenger_before else new.elo_opponent_before end + coalesce(d, 0);
          res := case when new.reported_result = 'draw' then 'Pareggio'
                      when (new.reported_result = 'challenger') = (me = new.challenger_id) then 'Vittoria' else 'Sconfitta' end;
          perform public._notify(me, 'ladder_result', '🏆 ' || res || ' con ' || case when me = new.challenger_id then o else c end,
            format('Risultato confermato (%s): Elo %s%s, ora %s.', new.format, case when coalesce(d, 0) >= 0 then '+' else '' end, coalesce(d, 0), e),
            'index.html#/sfide', 'ladder_match', new.id);
        end loop;
      elsif new.status = 'cancelled' then
        for me in select x from unnest(array[new.challenger_id, new.opponent_id]) x where actor is null or x <> actor loop
          perform public._notify(me, 'ladder_cancelled', '🚫 Sfida annullata',
            format('La sfida %s tra %s e %s è stata annullata.', new.format, c, o), 'index.html#/sfide', 'ladder_match', new.id);
        end loop;
      elsif new.status = 'expired' then
        perform public._notify(new.challenger_id, 'ladder_expired', '⌛ Sfida scaduta',
          format('%s non ha risposto in tempo alla tua sfida %s.', o, new.format), 'index.html#/sfide', 'ladder_match', new.id);
      end if;
    end if;
  exception when others then null;                                                     -- un avviso non blocca mai la sfida
  end;
  return null;
end $$;
drop trigger if exists notify_ladder on public.ladder_matches;
create trigger notify_ladder after insert or update of status on public.ladder_matches for each row execute function public._trg_notify_ladder();

-- la notifica di prova porta alla nuova app
create or replace function public.push_send_test() returns void language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','moderator','admin']::public.app_role[]);
begin
  if coalesce(public._setting('notifications_enabled'), 1) <> 1 then raise exception 'Le notifiche sono spente'; end if;
  if exists (select 1 from public.notifications where user_id = v and kind = 'test' and created_at > clock_timestamp() - interval '20 seconds') then
    raise exception 'Aspetta qualche secondo prima di una nuova prova'; end if;
  insert into public.notifications (user_id, kind, title, body, url, ref_type, ref_id)
    values (v, 'test', '🔔 Notifica di prova', 'Se vedi questo messaggio, le notifiche funzionano su questo dispositivo.', 'index.html#/profilo', 'test', gen_random_uuid());
end $$;

revoke all on function public._notify(uuid, text, text, text, text, text, uuid), public._trg_notify_ladder() from public, anon, authenticated;
revoke all on function public.push_send_test() from public, anon;
grant execute on function public.push_send_test() to authenticated;

commit;

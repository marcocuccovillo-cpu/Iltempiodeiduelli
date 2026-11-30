-- Annulla la migrazione 058: rimette avvisi, preferenze e link delle sfide com'erano (i tipi di notifica in più restano ammessi, non fanno danni).
begin;
create or replace function public._notify(p_user uuid, p_kind text, p_title text, p_body text, p_url text, p_ref_type text, p_ref uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_ok boolean;
begin
  if coalesce(public._setting('notifications_enabled'), 1) <> 1 then return; end if;
  select case when p_kind = 'bounty_received' then coalesce(bounty, true)
              when p_kind in ('ladder_challenge','ladder_accepted','ladder_declined','ladder_correction') then coalesce(ladder, true)
              else coalesce(hunt, true) end
    into v_ok from public.notification_prefs where user_id = p_user;
  if not found then v_ok := true; end if;                                              -- nessuna preferenza salvata = tutto acceso
  if not v_ok then return; end if;
  insert into public.notifications (user_id, kind, title, body, url, ref_type, ref_id) values (p_user, p_kind, p_title, p_body, p_url, p_ref_type, p_ref)
    on conflict (user_id, kind, ref_id) do nothing;
end $$;

create or replace function public._trg_notify_ladder() returns trigger language plpgsql security definer set search_path = public as $$
declare v_nick text; v_hunt integer; v_pref boolean;
begin
  begin
    if tg_op = 'INSERT' and new.status = 'pending' then
      select nickname into v_nick from public.profiles where id = new.challenger_id;
      select coalesce(sum(amount), 0)::integer into v_hunt from public.bounties          -- la parte che il cacciatore potrebbe davvero incassare
        where target_id = new.opponent_id and status = 'active' and creator_id <> new.challenger_id;
      select coalesce(hunt, true) into v_pref from public.notification_prefs where user_id = new.opponent_id;
      if not found then v_pref := true; end if;
      if new.kind in ('bounty','both') and v_hunt > 0 and v_pref then
        perform public._notify(new.opponent_id, 'bounty_challenge', 'Sfida per la tua taglia!',
          case when new.kind = 'bounty'
            then format('%s ti ha sfidato (%s) per riscuotere la taglia da %s BC che hai addosso. Nessun Elo in gioco: conta solo per la taglia.', coalesce(v_nick, 'Un duellante'), new.format, v_hunt)
            else format('%s ti ha sfidato in Ladder (%s) per riscuotere la taglia da %s BC che hai addosso. In gioco anche l''Elo.', coalesce(v_nick, 'Un duellante'), new.format, v_hunt) end,
          'black-market.html#/ladder', 'ladder_match', new.id);
      else                                                                              -- Ladder normale (o "sfida per la taglia" spento): sfida Ladder
        perform public._notify(new.opponent_id, 'ladder_challenge', 'Nuova sfida in Ladder',
          format('%s ti ha sfidato in Ladder (%s).', coalesce(v_nick, 'Un duellante'), new.format),
          'black-market.html#/ladder', 'ladder_match', new.id);
      end if;
    elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status in ('accepted','declined') then
      select nickname into v_nick from public.profiles where id = new.opponent_id;
      if new.status = 'accepted' then
        perform public._notify(new.challenger_id, 'ladder_accepted', 'Sfida accettata',
          format('%s ha accettato la tua sfida (%s). Giocate e inviate il risultato dalla Ladder.', coalesce(v_nick, 'Il duellante'), new.format),
          'black-market.html#/ladder', 'ladder_match', new.id);
      else
        perform public._notify(new.challenger_id, 'ladder_declined', 'Sfida rifiutata',
          format('%s ha rifiutato la tua sfida (%s).', coalesce(v_nick, 'Il duellante'), new.format),
          'black-market.html#/ladder', 'ladder_match', new.id);
      end if;
    end if;
  exception when others then null;
  end;
  return null;
end $$;

create or replace function public.push_send_test() returns void language plpgsql security definer set search_path = public as $$
declare v uuid := public._need_role(array['user','organizer','admin']::public.app_role[]);
begin
  if coalesce(public._setting('notifications_enabled'), 1) <> 1 then raise exception 'Le notifiche sono spente'; end if;
  if exists (select 1 from public.notifications where user_id = v and kind = 'test' and created_at > clock_timestamp() - interval '20 seconds') then
    raise exception 'Aspetta qualche secondo prima di una nuova prova'; end if;
  insert into public.notifications (user_id, kind, title, body, url, ref_type, ref_id)
    values (v, 'test', 'Notifica di prova', 'Se vedi questo messaggio, le notifiche funzionano su questo dispositivo.', 'black-market.html#/notifiche', 'test', gen_random_uuid());
end $$;
drop trigger if exists notify_ladder on public.ladder_matches;
create trigger notify_ladder after insert or update of status on public.ladder_matches for each row execute function public._trg_notify_ladder();
revoke all on function public._notify(uuid, text, text, text, text, text, uuid), public._trg_notify_ladder() from public, anon, authenticated;
revoke all on function public.push_send_test() from public, anon;
grant execute on function public.push_send_test() to authenticated;
commit;

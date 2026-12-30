-- Closing reflection for both versions of Who's in Control.
-- Room membership is authenticated by the existing unguessable session token.
-- Names are never returned or attached to the text answers; ratings are counters.
create or replace function public.control_reflection(p_action text,p_room text,p_token uuid,p_data jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare
 c text:=upper(trim(coalesce(p_room,''))); s jsonb; ht uuid; p jsonb; v2 boolean:=false; is_host boolean; rid text; rf jsonb; cnt int; rating text; a text; b text; result jsonb;
begin
 if p_token is null or char_length(c)<>6 then raise exception 'Join the room first'; end if;
 select state,host_token into s,ht from public.control_rooms_v2
  where code=c and touched_at>=now()-interval '6 hours'
  and (host_token=p_token or exists(select 1 from jsonb_array_elements(state->'players') x where x->>'token'=p_token::text)) for update;
 v2:=found;
 if not v2 then
  select state,host_token into s,ht from public.control_rooms
   where code=c and touched_at>=now()-interval '6 hours'
   and (host_token=p_token or exists(select 1 from jsonb_array_elements(state->'players') x where x->>'token'=p_token::text)) for update;
  if not found then raise exception 'Join the room first'; end if;
 end if;
 is_host:=ht=p_token;
 if not is_host then 
  select x into p from jsonb_array_elements(s->'players') x where x->>'token'=p_token::text;
  rid:=p->>'id';
  if rid is null then raise exception 'Join the room first';end if;
 end if;
 rf:=s->'reflection';
 if p_action='open' then
  if not is_host then raise exception 'Only the facilitator can open reflection'; end if;
  if s->>'phase' not in ('lobby','results') then raise exception 'Finish the game first'; end if;
  if rf is null then 
   rf:=jsonb_build_object('phase','open','submitted','{}'::jsonb,'ratings',jsonb_build_array(0,0,0,0,0),'thoughts','{}'::jsonb,'steps','{}'::jsonb);
  end if;
 elsif p_action='submit' then
  if is_host or rf is null or rf->>'phase'<>'open' then raise exception 'Reflection is not open'; end if;
  if not (rf->'submitted' ? rid) then
   rating:=coalesce(p_data->>'rating','');
   if rating not in ('','1','2','3','4','5') then raise exception 'Choose a number from 1 to 5'; end if;
   a:=left(trim(coalesce(p_data->>'thought','')),500);
   b:=left(trim(coalesce(p_data->>'step','')),500);
   if rating<>'' then
    rf:=jsonb_set(rf,array['ratings',(rating::int-1)::text],to_jsonb((rf #>> array['ratings',(rating::int-1)::text])::int+1));
   end if;
   if a<>'' then rf:=jsonb_set(rf,array['thoughts',gen_random_uuid()::text],to_jsonb(a),true); end if;
   if b<>'' then rf:=jsonb_set(rf,array['steps',gen_random_uuid()::text],to_jsonb(b),true); end if;
   rf:=jsonb_set(rf,array['submitted',rid],'true'::jsonb,true);
  end if;
 elsif p_action='reveal' then
  if not is_host or rf is null then raise exception 'Only the facilitator can reveal';end if;
  rf:=jsonb_set(rf,'{phase}','"closed"'::jsonb);
 elsif p_action<>'state' then raise exception 'Unknown reflection action'; 
 end if;
 if rf is null then return jsonb_build_object('phase','waiting'); end if;
 if p_action<>'state' then
  if v2 then update public.control_rooms_v2 set state=jsonb_set(s,'{reflection}',rf,true),touched_at=now() where code=c;
  else update public.control_rooms set state=jsonb_set(s,'{reflection}',rf,true),touched_at=now() where code=c;end if;
 end if;
 if not is_host then
  return jsonb_build_object('phase',rf->>'phase','submitted',rf->'submitted' ? rid);
 end if;
 select count(*) into cnt from jsonb_object_keys(rf->'submitted');
 result:=jsonb_build_object('phase',rf->>'phase','count',jsonb_array_length(s->'players'),'received',cnt);
 if rf->>'phase'='closed' then
  result:=result||jsonb_build_object('ratings',rf->'ratings',
   'thoughts',(select coalesce(jsonb_agg(value order by key),'[]'::jsonb) from jsonb_each_text(rf->'thoughts')),
   'steps',(select coalesce(jsonb_agg(value order by key),'[]'::jsonb) from jsonb_each_text(rf->'steps')));
 end if;
 return result;
end;
$$;
revoke all on function public.control_reflection(text,text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.control_reflection(text,text,uuid,jsonb) to anon,authenticated;
notify pgrst, 'reload schema';


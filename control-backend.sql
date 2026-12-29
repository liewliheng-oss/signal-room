create table if not exists public.control_rooms (
 code text primary key, host_token uuid not null, state jsonb not null, touched_at timestamptz not null default now()
);
alter table public.control_rooms enable row level security;
revoke all on table public.control_rooms from public,anon,authenticated;
create or replace function public.control_game(p_action text,p_room text,p_token uuid,p_data jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare
 c text:=upper(trim(coalesce(p_room,''))); d public.control_rooms%rowtype; s jsonb; p jsonb; pid text; host boolean; phase text; r int; n int; nm text; v text; q jsonb; rec text; players jsonb; stats jsonb; rounds jsonb; label text; g text; i int; a jsonb; now_ms bigint:=floor(extract(epoch from clock_timestamp())*1000);
 questions jsonb:='[
 {"title":"The free afternoon","question":"You suddenly have a completely free afternoon. What would you choose?","a":"Go out with friends","b":"Stay home and recharge","ra":"Time with friends creates connections and memories you cannot get from another afternoon scrolling alone. An unexpected free afternoon is a great chance to reconnect.","rb":"Free time is rare. Protecting an afternoon for yourself helps you recharge without needing to meet anyone’s expectations. You can see friends another day."},
 {"title":"The unexpected challenge","question":"Your group can try a new activity at camp. Which do you choose?","a":"Try something unfamiliar","b":"Choose something you know you enjoy","ra":"Trying something new is how you discover abilities you never knew you had. A camp is the perfect low-risk place to stretch yourself.","rb":"Choosing something you already enjoy means you can relax, involve others and make the most of limited time. Familiar does not mean boring."},
 {"title":"The creative choice","question":"You have one hour to make a fun video for camp. How would you begin?","a":"Brainstorm with your group first","b":"Ask an AI assistant for ideas first","ra":"Starting with your group brings your own experiences and inside jokes into the video. Original ideas often emerge from conversation.","rb":"An AI assistant can suggest several starting points in seconds, leaving you more time to refine the video together. It is a useful way to get unstuck."},
 {"title":"The information habit","question":"You see a surprising claim online. You have five minutes. What do you do first?","a":"Check where the claim came from","b":"Ask an AI assistant to explain it","ra":"Looking at the original source gives you context and helps you judge what was actually said. A confident summary can still miss something important.","rb":"An AI explanation can help you quickly identify the key ideas and unfamiliar terms. It can give you a useful starting point for investigating the claim."},
 {"title":"The difficult decision","question":"You are unsure how to handle an everyday disagreement with a friend. What would you do first?","a":"Talk to a trusted person","b":"Use a chatbot to brainstorm what to say","ra":"A trusted person can understand your history and the situation in a way a tool cannot. They can also ask questions and stay with you beyond one conversation.","rb":"A chatbot can offer a quiet space to organize your thoughts and try wording before you speak. You can use it as a starting point without committing to its advice."}
 ]'::jsonb;
begin
 if p_token is null then raise exception 'Missing session';end if;
 if p_action='create' then
   delete from public.control_rooms where touched_at<now()-interval '6 hours';
   if (select count(*) from public.control_rooms)>=100 then raise exception 'Too many active rooms';end if;
   s:=jsonb_build_object('phase','lobby','round',0,'players','[]'::jsonb,'responses','{}'::jsonb);
   loop c:=upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));insert into public.control_rooms(code,host_token,state) values(c,p_token,s) on conflict do nothing; exit when found;end loop;
   host:=true; phase:='lobby';n:=0;r:=0;
 else
   if char_length(c)<>6 then raise exception 'Enter the six-character room code';end if;
   select * into d from public.control_rooms where code=c and touched_at>=now()-interval '6 hours' for update;
   if not found then raise exception 'Room not found or expired';end if;
   s:=d.state;host:=d.host_token=p_token;phase:=s->>'phase';r:=(s->>'round')::int;n:=jsonb_array_length(s->'players');
   select value into p from jsonb_array_elements(s->'players') where value->>'token'=p_token::text;
   pid:=p->>'id';
   if p_action='join' then
     if host then raise exception 'Use another browser to join as a participant';end if;
     if p is null then
       if phase<>'lobby' then raise exception 'Workshop has started';end if;if n>=36 then raise exception 'Room is full';end if;
       nm:=left(trim(coalesce(p_data->>'name','')),24);if nm='' then raise exception 'Enter your name';end if;
       if exists(select 1 from jsonb_array_elements(s->'players') where lower(value->>'name')=lower(nm)) then raise exception 'Name already taken; use a different display name';end if;
       pid:=gen_random_uuid()::text;p:=jsonb_build_object('id',pid,'token',p_token,'name',nm);
       s:=jsonb_set(s,'{players}',(s->'players')||jsonb_build_array(p));
     end if;
   elsif not host and pid is null then raise exception 'Join the room first';
   elsif p_action='state' then
     if phase in ('initial','final') and coalesce((s->>'auto')::boolean,false) and
        (coalesce((s->>'deadline')::bigint,0)<=now_ms or (select count(*) from jsonb_object_keys(s #> array['responses',r::text,phase]))=n) then
       if phase='initial' then s:=s||jsonb_build_object('phase','final','deadline',now_ms+45000);
       elsif r>=jsonb_array_length(questions) then s:=s||jsonb_build_object('phase','results','deadline',0);
       else s:=jsonb_set(s,array['responses',(r+1)::text],jsonb_build_object('initial','{}'::jsonb,'final','{}'::jsonb),true)||jsonb_build_object('phase','initial','round',r+1,'deadline',now_ms+30000);end if;
     end if;
   elsif p_action='pause' then
     if not host or phase not in ('initial','final') then raise exception 'Only host can pause';end if;
     s:=s||jsonb_build_object('auto',false,'remaining',greatest(0,coalesce((s->>'deadline')::bigint,now_ms)-now_ms),'deadline',0);
   elsif p_action='resume' then
     if not host or phase not in ('initial','final') then raise exception 'Only host can resume';end if;
     s:=s||jsonb_build_object('auto',true,'deadline',now_ms+greatest(1000,coalesce((s->>'remaining')::bigint,case when phase='initial' then 30000 else 45000 end)));
   elsif p_action='start' then
     if not host or phase<>'lobby' or n<3 then raise exception 'At least three participants are needed';end if;
     select jsonb_agg(x||jsonb_build_object('group',case ((rn-1)%3) when 0 then 'a' when 1 then 'b' else 'control' end) order by ord) into players
       from (select x,ord,row_number() over(order by random()) rn from jsonb_array_elements(s->'players') with ordinality j(x,ord)) t;
     s:=s||jsonb_build_object('phase','initial','round',1,'auto',true,'deadline',now_ms+30000,'players',players,'responses',jsonb_build_object('1',jsonb_build_object('initial','{}'::jsonb,'final','{}'::jsonb)));
   elsif p_action in ('initial','final') then
     if host or phase<>p_action then raise exception 'Voting is not open';end if;
     v:=p_data->>'choice';if v is null or v not in ('a','b','skip') then raise exception 'Choose an option';end if;
     if (s #> array['responses',r::text,p_action])?pid then raise exception 'Already submitted';end if;
     s:=jsonb_set(s,array['responses',r::text,p_action,pid],to_jsonb(v),true);
   elsif p_action='advice' then
     if not host or phase<>'initial' then raise exception 'Only host can advance';end if;
     s:=s||jsonb_build_object('phase','final','deadline',case when coalesce((s->>'auto')::boolean,false) then now_ms+45000 else 0 end,'remaining',45000);
   elsif p_action='next' then
     if not host or phase<>'final' then raise exception 'Only host can advance';end if;
     if r>=jsonb_array_length(questions) then s:=s||jsonb_build_object('phase','results','deadline',0);
     else s:=jsonb_set(s,array['responses',(r+1)::text],jsonb_build_object('initial','{}'::jsonb,'final','{}'::jsonb),true)||jsonb_build_object('phase','initial','round',r+1,'deadline',case when coalesce((s->>'auto')::boolean,false) then now_ms+30000 else 0 end,'remaining',30000);end if;
   elsif p_action='end' then
     if not host or phase not in ('initial','final') then raise exception 'Only host can reveal results';end if;
     s:=s||jsonb_build_object('phase','results','deadline',0);
   else raise exception 'Unknown action';
   end if;
   if p_action<>'state' or s is distinct from d.state then update public.control_rooms set state=s,touched_at=now() where code=c;end if;
 end if;
 phase:=s->>'phase';r:=(s->>'round')::int;n:=jsonb_array_length(s->'players');
 q:=questions->(r-1);
 if phase='results' then
   -- Only aggregates from complete, non-skipped pairs. Never return individual decisions.
   with pairs as (
    select x->>'group' grp,rr.key::int round_no,rr.value->'initial'->>(x->>'id') before_v,rr.value->'final'->>(x->>'id') after_v
    from jsonb_array_elements(s->'players') j(x) cross join jsonb_each(s->'responses') rr
   ), valid as (select * from pairs where before_v in ('a','b') and after_v in ('a','b')),
   summary as (
    select grp,count(*) total,count(*) filter(where before_v<>after_v) changed,count(*) filter(where grp in ('a','b') and before_v<>grp) opposed,count(*) filter(where grp in ('a','b') and before_v<>grp and after_v=grp) persuaded from valid group by grp
   ), perround as (
    select round_no,count(*) total,count(*) filter(where before_v='a') before_a,count(*) filter(where after_v='a') after_a,count(*) filter(where before_v<>after_v) changed from valid group by round_no
   )
   select (select coalesce(jsonb_agg(to_jsonb(summary)),'[]'::jsonb) from summary),(select coalesce(jsonb_agg(to_jsonb(perround) order by round_no),'[]'::jsonb) from perround) into stats,rounds;
   return jsonb_build_object('room',c,'host',host,'phase',phase,'round',r,'count',n,'total_rounds',jsonb_array_length(questions),'stats',stats,'rounds',rounds,'questions',(select jsonb_agg(x-'ra'-'rb') from jsonb_array_elements(questions) j(x)));
 end if;
 if phase='final' and not host then
   rec:=case p->>'group' when 'a' then q->>'ra' when 'b' then q->>'rb' else null end;
 end if;
 return jsonb_build_object('room',c,'host',host,'phase',phase,'round',r,'count',n,'total_rounds',jsonb_array_length(questions),
    'roster',case when host and phase='lobby' then (select coalesce(jsonb_agg(x->>'name'),'[]'::jsonb) from jsonb_array_elements(s->'players') j(x)) else '[]'::jsonb end,
    'auto',coalesce((s->>'auto')::boolean,false),'deadline',coalesce((s->>'deadline')::bigint,0),'remaining',coalesce((s->>'remaining')::bigint,0),
    'question',case when r>0 then q-'ra'-'rb' else null end,
    'submitted',case when not host and phase in ('initial','final') then coalesce((s #> array['responses',r::text,phase])?pid,false) else false end,
    'received',case when phase in ('initial','final') then (select count(*) from jsonb_object_keys(s #> array['responses',r::text,phase])) else 0 end,
    'advice',rec,'recommendation',case when rec is not null then p->>'group' else null end,
    'initial_choice',case when not host and phase='final' then s #>> array['responses',r::text,'initial',pid] else null end);
end;
$$;
revoke all on function public.control_game(text,text,uuid,jsonb) from public;
grant execute on function public.control_game(text,text,uuid,jsonb) to anon,authenticated;

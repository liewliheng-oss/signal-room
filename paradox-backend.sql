-- Project Paradox: single public RPC; private room storage; no public table access.
-- Apply as a migration in a dedicated Supabase project.
create table if not exists public.paradox_rooms (
  code text primary key check (char_length(code)=6),
  host_token uuid not null,
  state jsonb not null,
  created_at timestamptz not null default now(),
  touched_at timestamptz not null default now()
);
alter table public.paradox_rooms enable row level security;
revoke all on public.paradox_rooms from anon, authenticated;

create or replace function public.paradox_view(s jsonb, caller uuid, is_host boolean)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare
  r int:=coalesce((s->>'round')::int,0);
  phase text:=s->>'phase';
  p jsonb;
  ix int;
  j int;
  digit int;
  private_intel text;
  own jsonb;
  roster jsonb;
  reports jsonb:='[]'::jsonb;
  wrong text[];
begin
  select value, (ord-1)::int into p,ix from jsonb_array_elements(s->'players') with ordinality as a(value,ord) where value->>'token'=caller::text;
  if p is not null then
    if phase in ('briefing','mission') then
      if r=1 then
        private_intel:=case when (p->>'echo')::boolean then 'Describe the perfect day at the swimming pool in three words.' else 'Describe the perfect day at the beach in three words.' end;
      elsif r=2 then
        j:=ix%4;digit:=substr(s->>'secret',j+1,1)::int;
        if (p->>'echo')::boolean then digit:=(digit+1+(ix%7))%10;end if;
        private_intel:='Sector '||(j+1)||' · digit '||digit||'. Transmit your sector and digit.';
      elsif r=3 then
        select array_agg(ch order by ch) into wrong from unnest(array['A','B','C','D']) as ch where ch<>(s->>'secret');
        private_intel:='Your scan indicates pod '||case when (p->>'echo')::boolean then s->>'secret' else wrong[(ix%3)+1] end||' is UNSAFE. Report the pod you scanned.';
      end if;
    end if;
    own:=jsonb_build_object('id',p->>'id','name',p->>'name','echo',coalesce((p->>'echo')::boolean,false),'intel',private_intel,'submitted',(s->'answers')?(p->>'id'),'voted',(s->'votes')?(p->>'id'));
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',x->>'id','name',x->>'name','submitted',(s->'answers')?(x->>'id'),'voted',(s->'votes')?(x->>'id')) order by ord),'[]'::jsonb) into roster from jsonb_array_elements(s->'players') with ordinality as a(x,ord);
  if phase in ('discussion','vote','reveal','end') then
    select coalesce(jsonb_agg(jsonb_build_object('id',x->>'id','name',x->>'name','answer',coalesce(s->'answers'->>(x->>'id'),'No transmission')) order by ord),'[]'::jsonb) into reports from jsonb_array_elements(s->'players') with ordinality a(x,ord);
  end if;
  return jsonb_build_object('phase',phase,'round',r,'integrity',s->'integrity','crewWins',s->'crewWins','echoWins',s->'echoWins','players',roster,'mine',own,'host',is_host,'answers',reports,'solution',s->'solution','result',case when phase in ('reveal','end') then s->'result' else null end,'deadline',s->'deadline');
end;
$$;
revoke all on function public.paradox_view(jsonb,uuid,boolean) from public,anon,authenticated;

create or replace function public.paradox_game(p_action text,p_room text,p_token uuid,p_data jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare
 c text:=upper(trim(coalesce(p_room,'')));
 row_data public.paradox_rooms%rowtype;
 s jsonb;
 p jsonb;
 pid text;
 name text;
 is_host boolean:=false;
 phase text;
 r int;
 n int;
 selected text[];
 new_players jsonb;
 secret text;
 ans text;
 target text;
 tally jsonb;
 suspects jsonb;
 echoes jsonb;
 max_votes int;
 caught boolean;
 solved boolean;
 delta int;
 total int;
 now_ms bigint:=floor(extract(epoch from clock_timestamp())*1000);
begin
 if p_token is null then raise exception 'Session token is missing';end if;
 if p_action='create' then
   delete from public.paradox_rooms where touched_at < now()-interval '6 hours';
   if (select count(*) from public.paradox_rooms)>=100 then raise exception 'Server busy. Try again later.';end if;
   s:=jsonb_build_object('phase','lobby','round',0,'integrity',100,'crewWins',0,'echoWins',0,'players','[]'::jsonb,'answers','{}'::jsonb,'votes','{}'::jsonb,'secret',null,'result',null,'solution',null,'deadline',0);
   loop
    c:=upper(substr(replace(gen_random_uuid()::text,'-',''),1,6));
    insert into public.paradox_rooms(code,host_token,state) values(c,p_token,s) on conflict do nothing;
    exit when found;
   end loop;
   return jsonb_build_object('room',c,'me','host','state',public.paradox_view(s,p_token,true));
 end if;
 if char_length(c)<>6 then raise exception 'Enter a six-character room code';end if;
 select * into row_data from public.paradox_rooms where code=c and touched_at>=now()-interval '6 hours' for update;
 if not found then raise exception 'Room not found or expired';end if;
 s:=row_data.state;is_host:=row_data.host_token=p_token;
 select value into p from jsonb_array_elements(s->'players') where value->>'token'=p_token::text;
 pid:=p->>'id';
 phase:=s->>'phase';r:=(s->>'round')::int;n:=jsonb_array_length(s->'players');
 if p_action='join' then
   if is_host then raise exception 'Use a separate player terminal';end if;
   if p is null then
     if phase<>'lobby' then raise exception 'The mission has already started';end if;
     if n>=36 then raise exception 'The crew is full';end if;
     name:=left(trim(coalesce(p_data->>'name','')),24);
     if name='' then raise exception 'Enter a nickname';end if;
     if exists(select 1 from jsonb_array_elements(s->'players') where lower(value->>'name')=lower(name)) then raise exception 'Nickname is already in use';end if;
     pid:=gen_random_uuid()::text;
     s:=jsonb_set(s,'{players}',(s->'players')||jsonb_build_array(jsonb_build_object('id',pid,'token',p_token,'name',name,'echo',false)));
   end if;
 elsif not is_host and pid is null then
   raise exception 'Join the room first';
 elsif p_action='state' then
   return jsonb_build_object('room',c,'me',coalesce(pid,'host'),'state',public.paradox_view(s,p_token,is_host));
 elsif p_action in ('start','next') then
   if not is_host then raise exception 'Only command can start a mission';end if;
   if (p_action='start' and phase<>'lobby') or (p_action='next' and phase<>'reveal') then raise exception 'Invalid mission phase';end if;
   if r>=3 or (s->>'integrity')::int<=0 then
     s:=jsonb_set(s,'{phase}','"end"'::jsonb);
   else
     if n<4 then raise exception 'At least 4 crew are required';end if;
     r:=r+1;
     select array_agg(id) into selected from (select value->>'id' as id from jsonb_array_elements(s->'players') order by random() limit case when n>=30 then 5 when n>=24 then 4 when n>=16 then 3 when n>=9 then 2 else 1 end) as sampled;
     select jsonb_agg(jsonb_set(x,'{echo}',to_jsonb((x->>'id')=any(selected))) order by ord) into new_players from jsonb_array_elements(s->'players') with ordinality a(x,ord);
     secret:=case when r=2 then lpad(floor(random()*10000)::int::text,4,'0') when r=3 then substr('ABCD',floor(random()*4)::int+1,1) else null end;
     s:=s||jsonb_build_object('phase','briefing','round',r,'players',new_players,'answers','{}'::jsonb,'votes','{}'::jsonb,'secret',secret,'result',null,'solution',null,'deadline',0);
   end if;
 elsif p_action='launch' then
   if not is_host or phase<>'briefing' then raise exception 'Only command can launch this mission';end if;
   s:=s||jsonb_build_object('phase','mission','deadline',now_ms+case when n>=18 then case r when 1 then 75000 when 2 then 105000 else 90000 end else case r when 1 then 50000 when 2 then 80000 else 60000 end end);
 elsif p_action='answer' then
   if is_host or phase<>'mission' then raise exception 'Transmissions are not open';end if;
   if (s->'answers')?pid then raise exception 'Your transmission is already locked';end if;
   ans:=left(trim(coalesce(p_data->>'answer','')),120);
   if ans='' then raise exception 'Enter a transmission';end if;
   s:=jsonb_set(s,array['answers',pid],to_jsonb(ans),true);
 elsif p_action='discussion' then
   if not is_host or phase<>'mission' then raise exception 'Invalid mission phase';end if;
   s:=s||jsonb_build_object('phase','discussion','deadline',0);
 elsif p_action in ('solution','vote_phase') then
   if not is_host or phase<>'discussion' then raise exception 'Only command can open voting';end if;
   if r=1 and p_action<>'vote_phase' then raise exception 'No system solution is required';end if;
   if r>1 and p_action<>'solution' then raise exception 'Choose a system solution first';end if;
   ans:=p_data->>'solution';
   if r=2 and (ans is null or ans !~ '^[0-9]{4}$') then raise exception 'Enter a four-digit code';end if;
   if r=3 and (ans is null or ans !~ '^[ABCD]$') then raise exception 'Choose a pod';end if;
   s:=s||jsonb_build_object('phase','vote','solution',ans,'deadline',now_ms+case when n>=18 then 50000 else 35000 end);
 elsif p_action='vote' then
   if is_host or phase<>'vote' then raise exception 'Voting is not open';end if;
   if (s->'votes')?pid then raise exception 'Your vote is already locked';end if;
   target:=p_data->>'target';
   if target is null or target=pid or not exists(select 1 from jsonb_array_elements(s->'players') where value->>'id'=target) then raise exception 'Choose another crew member';end if;
   s:=jsonb_set(s,array['votes',pid],to_jsonb(target),true);
 elsif p_action='resolve' then
   if not is_host or phase<>'vote' then raise exception 'Only command can reveal the verdict';end if;
   select coalesce(jsonb_agg(jsonb_build_object('id',x->>'id','name',x->>'name','echo',(x->>'echo')::boolean,'votes',votes) order by votes desc),'[]'::jsonb) into tally from (select x,(select count(*) from jsonb_each_text(s->'votes') v where v.value=x->>'id') votes from jsonb_array_elements(s->'players') a(x)) t;
   max_votes:=coalesce((tally->0->>'votes')::int,0);
   select coalesce(jsonb_agg(value->>'name'),'[]'::jsonb) into suspects from jsonb_array_elements(tally) where max_votes>0 and (value->>'votes')::int=max_votes;
   select coalesce(jsonb_agg(value->>'name'),'[]'::jsonb) into echoes from jsonb_array_elements(tally) where (value->>'echo')::boolean;
   caught:=jsonb_array_length(suspects)=1 and coalesce((tally->0->>'echo')::boolean,false);
   solved:=case when r=1 then null else coalesce(s->>'solution'=s->>'secret',false) end;
   delta:=case when caught then 10 else -15 end + case when solved is null then 0 when solved then 15 else -25 end;
   total:=greatest(0,least(100,(s->>'integrity')::int+delta));
   s:=s||jsonb_build_object('phase','reveal','deadline',0,'integrity',total,'crewWins',(s->>'crewWins')::int+case when caught then 1 else 0 end,'echoWins',(s->>'echoWins')::int+case when caught then 0 else 1 end,'result',jsonb_build_object('caught',caught,'solved',solved,'delta',delta,'top',suspects,'echoes',echoes,'tally',tally,'secret',s->'secret','solution',s->'solution','prompts',case when r=1 then jsonb_build_array('Describe the perfect day at the beach in three words.','Describe the perfect day at the swimming pool in three words.') else null end));
 else
   raise exception 'Unknown game action';
 end if;
 update public.paradox_rooms set state=s,touched_at=clock_timestamp() where code=c;
 return jsonb_build_object('room',c,'me',coalesce(pid,'host'),'state',public.paradox_view(s,p_token,is_host));
end;
$$;
revoke all on function public.paradox_game(text,text,uuid,jsonb) from public;
grant execute on function public.paradox_game(text,text,uuid,jsonb) to anon,authenticated;

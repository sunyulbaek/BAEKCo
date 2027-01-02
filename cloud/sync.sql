-- BAEKCo: 계정별 서버 목록과 기기. 본인 줄만 읽고 쓴다. 암호와 비밀 열쇠는 올리지 않는다
create table if not exists public.baekco_servers (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  id text not null check (length(id) between 3 and 300),
  name text not null default '' check (length(name) <= 80),
  host text not null check (host ~ '^[A-Za-z0-9._:-]{1,255}$' and host !~ '^-'),
  username text not null check (username ~ '^[A-Za-z0-9._-]{1,64}$' and username !~ '^-'),
  port int not null default 22 check (port between 1 and 65535),
  host_keys text[] not null default '{}' check (cardinality(host_keys) <= 10 and length(array_to_string(host_keys, ',')) <= 8000),
  gui boolean not null default false,
  deleted boolean not null default false,
  at bigint not null,
  primary key (user_id, id)
);
create table if not exists public.baekco_devices (
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  id text not null check (length(id) between 6 and 64),
  name text not null default '' check (length(name) <= 80),
  pubkey text not null check (pubkey ~ '^ecdsa-sha2-nistp256 [A-Za-z0-9+/=]{100,200}$'),
  at bigint not null,
  primary key (user_id, id)
);
alter table public.baekco_servers enable row level security;
alter table public.baekco_devices enable row level security;
revoke all on public.baekco_servers, public.baekco_devices from anon, authenticated;
grant select, insert, update, delete on public.baekco_servers, public.baekco_devices to authenticated;
drop policy if exists baekco_servers_own on public.baekco_servers;
create policy baekco_servers_own on public.baekco_servers for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
drop policy if exists baekco_devices_own on public.baekco_devices;
create policy baekco_devices_own on public.baekco_devices for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
-- 한 계정이 너무 많이 쌓지 못하게
create or replace function public.baekco_limit() returns trigger language plpgsql security invoker set search_path = '' as $$
declare n int; begin
  execute format('select count(*) from public.%I where user_id = $1', tg_table_name) into n using new.user_id;
  if n >= 200 then raise exception 'too many rows'; end if; return new; end $$;
drop trigger if exists baekco_servers_limit on public.baekco_servers;
create trigger baekco_servers_limit before insert on public.baekco_servers for each row execute function public.baekco_limit();
drop trigger if exists baekco_devices_limit on public.baekco_devices;
create trigger baekco_devices_limit before insert on public.baekco_devices for each row execute function public.baekco_limit();
notify pgrst, 'reload schema';

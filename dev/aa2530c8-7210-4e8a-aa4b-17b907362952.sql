-- ============================================================================
-- 外星人中转站 NEXUS-9 · 数据库结构导出
-- 导出时间：2026-12-31    适用：Supabase / PostgreSQL
-- 内容：表、注释、约束、索引、RLS 策略、授权、函数、存储桶
-- 用法：在目标 Supabase 项目的 SQL Editor 中整体执行即可重建
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 0. 扩展
-- ----------------------------------------------------------------------------
create extension if not exists pgcrypto with schema extensions;


-- ----------------------------------------------------------------------------
-- 1. 传送门主表
-- ----------------------------------------------------------------------------
create table if not exists public.portals (
    id                  uuid        primary key default gen_random_uuid(),
    portal_name         text        not null,
    target_url          text        not null,
    passcode_hint       text,
    sector              text,
    jump_count          integer     not null default 0,
    created_at          timestamptz not null default now(),
    portal_style        text        not null default 'jade',
    image_backdrop_url  text,
    xmas_theme          text,
    constraint portals_portal_name_check check (char_length(portal_name) >= 1 and char_length(portal_name) <= 40),
    constraint portals_target_url_check check (char_length(target_url) >= 4 and char_length(target_url) <= 2000)
);

comment on table  public.portals is '{{传送门}}外星人中转站里由访客创造的传送门，记录目标网址、口令哈希、提示与跃迁次数';
comment on column public.portals.id is '{{传送门编号}}每条传送门的唯一主键';
comment on column public.portals.portal_name is '{{传送门名称}}访客为传送门起的名字';
comment on column public.portals.target_url is '{{目标网址}}穿过传送门后抵达的完整网址';
comment on column public.portals.passcode_hint is '{{口令提示}}创建者留下的提示，帮助他人回忆口令';
comment on column public.portals.sector is '{{星区坐标}}传送门的星际坐标代号';
comment on column public.portals.jump_count is '{{跃迁次数}}口令校验通过并成功跃迁的累计次数';
comment on column public.portals.created_at is '{{建造时间}}传送门建成的时间';
comment on column public.portals.portal_style is '{{门的样子}}传送门外观预设：jade、amber、violet、rose';
comment on column public.portals.image_backdrop_url is '{{门背景图}}传送门卡片背景图的公开地址，可为空';
comment on column public.portals.xmas_theme is '{{圣诞配色}}传送门圣诞装饰的配色主题，可选 classic/gold/ice/berry，为空时按顺序自动轮换';

create index if not exists portals_created_at_idx on public.portals using btree (created_at desc);


-- ----------------------------------------------------------------------------
-- 2. 口令密钥表（历史遗留，客户端不可读写）
-- ----------------------------------------------------------------------------
create table if not exists public.portal_secrets (
    portal_id     uuid primary key,
    passcode_hash text not null,
    constraint portal_secrets_passcode_hash_check check (char_length(passcode_hash) = 64),
    constraint portal_secrets_portal_id_fkey foreign key (portal_id) references public.portals(id) on delete cascade
);

comment on table  public.portal_secrets is '{{口令密钥}}传送门口令的哈希摘要，仅可由数据库函数校验，客户端不可读写';
comment on column public.portal_secrets.portal_id is '{{传送门编号}}对应的传送门';
comment on column public.portal_secrets.passcode_hash is '{{口令哈希}}通行口令的 SHA-256 十六进制摘要';


-- ----------------------------------------------------------------------------
-- 3. 行级安全与授权
-- ----------------------------------------------------------------------------
alter table public.portals enable row level security;
alter table public.portal_secrets enable row level security;

drop policy if exists portals_public_read on public.portals;
create policy portals_public_read on public.portals
    for select to anon, authenticated
    using (true);

-- 站点无账号体系：访客只能读，写操作一律走下面的数据库函数
revoke all on table public.portals from anon, authenticated;
grant select on table public.portals to anon, authenticated;

revoke all on table public.portal_secrets from anon, authenticated;


-- ----------------------------------------------------------------------------
-- 4. 数据库函数（全部 SECURITY DEFINER）
-- ----------------------------------------------------------------------------
create or replace function public.create_portal(
    p_portal_name text,
    p_target_url text,
    p_passcode_hash text,
    p_passcode_hint text,
    p_sector text,
    p_style text
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_id uuid;
    v_name text := btrim(coalesce(p_portal_name, ''));
    v_url text := btrim(coalesce(p_target_url, ''));
    v_hash text := lower(btrim(coalesce(p_passcode_hash, '')));
    v_sector text := btrim(coalesce(p_sector, ''));
    v_style text := lower(btrim(coalesce(p_style, '')));
begin
    if char_length(v_name) = 0 or char_length(v_name) > 40 then
        raise exception '传送门名称需为 1 到 40 个字符';
    end if;
    if v_url !~* '^https?://[^[:space:]]+$' or char_length(v_url) > 2000 then
        raise exception '目标网址需以 http:// 或 https:// 开头';
    end if;
    if v_hash <> '' and v_hash !~ '^[0-9a-f]{64}$' then
        raise exception '口令摘要格式不正确';
    end if;
    if v_style not in ('jade', 'amber', 'violet', 'rose') then
        v_style := 'jade';
    end if;
    if v_sector = '' then
        v_sector := upper(substr(md5(random()::text), 1, 3)) || '-' || (1000 + floor(random() * 9000))::int;
    end if;
    v_sector := left(v_sector, 24);

    insert into public.portals (portal_name, target_url, passcode_hint, sector, portal_style)
    values (v_name, v_url, null, v_sector, v_style)
    returning id into v_id;

    if v_hash <> '' then
        insert into public.portal_secrets (portal_id, passcode_hash) values (v_id, v_hash);
    end if;

    return v_id;
end;
$$;

create or replace function public.count_portal_jump(p_portal_id uuid)
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
    update public.portals
    set jump_count = jump_count + 1
    where id = p_portal_id;
$$;

create or replace function public.delete_portal(p_portal_id uuid, p_passcode_hash text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_expected constant text := 'b3c40a7b876e6be8c9d08bc55e5739b5cd42d5ec482c9eb98ec220238553eb44';
begin
    if p_passcode_hash is null or lower(btrim(p_passcode_hash)) <> v_expected then
        return false;
    end if;

    delete from public.portals where id = p_portal_id;
    return true;
end;
$$;

create or replace function public.reset_portal_jumps(p_portal_id uuid, p_passcode_hash text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_expected constant text := 'b3c40a7b876e6be8c9d08bc55e5739b5cd42d5ec482c9eb98ec220238553eb44';
begin
    if p_passcode_hash is null or lower(btrim(p_passcode_hash)) <> v_expected then
        return false;
    end if;

    update public.portals set jump_count = 0 where id = p_portal_id;
    return true;
end;
$$;

create or replace function public.set_portal_style(p_portal_id uuid, p_style text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_style text := lower(btrim(coalesce(p_style, '')));
begin
    if v_style not in ('jade', 'amber', 'violet', 'rose') then
        return false;
    end if;

    update public.portals set portal_style = v_style where id = p_portal_id;
    return true;
end;
$$;

create or replace function public.set_portal_backdrop(p_portal_id uuid, p_url text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_url text := nullif(btrim(coalesce(p_url, '')), '');
begin
    if v_url is not null and char_length(v_url) > 1000 then
        return false;
    end if;

    update public.portals set image_backdrop_url = v_url where id = p_portal_id;
    return true;
end;
$$;

create or replace function public.set_portal_xmas_theme(p_portal_id uuid, p_theme text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_theme text := nullif(btrim(coalesce(p_theme, '')), '');
begin
    if v_theme is not null and v_theme not in ('classic', 'gold', 'ice', 'berry') then
        return false;
    end if;

    update public.portals set xmas_theme = v_theme where id = p_portal_id;
    return true;
end;
$$;

-- 旧版口令校验函数（前端已不再调用，保留以兼容历史数据）
create or replace function public.verify_portal_passcode(p_portal_id uuid, p_passcode_hash text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    v_match boolean;
begin
    if p_passcode_hash is null or char_length(p_passcode_hash) <> 64 then
        return false;
    end if;

    select (s.passcode_hash = lower(p_passcode_hash)) into v_match
    from public.portal_secrets s
    where s.portal_id = p_portal_id;

    if v_match is true then
        update public.portals
        set jump_count = jump_count + 1
        where id = p_portal_id;
        return true;
    end if;

    return false;
end;
$$;

-- 函数执行权限：先收回 PUBLIC，再单独授予访客角色
revoke all on function public.create_portal(text, text, text, text, text, text) from public;
revoke all on function public.count_portal_jump(uuid) from public;
revoke all on function public.delete_portal(uuid, text) from public;
revoke all on function public.reset_portal_jumps(uuid, text) from public;
revoke all on function public.set_portal_style(uuid, text) from public;
revoke all on function public.set_portal_backdrop(uuid, text) from public;
revoke all on function public.set_portal_xmas_theme(uuid, text) from public;
revoke all on function public.verify_portal_passcode(uuid, text) from public;

grant execute on function public.create_portal(text, text, text, text, text, text) to anon, authenticated;
grant execute on function public.count_portal_jump(uuid) to anon, authenticated;
grant execute on function public.delete_portal(uuid, text) to anon, authenticated;
grant execute on function public.reset_portal_jumps(uuid, text) to anon, authenticated;
grant execute on function public.set_portal_style(uuid, text) to anon, authenticated;
grant execute on function public.set_portal_backdrop(uuid, text) to anon, authenticated;
grant execute on function public.set_portal_xmas_theme(uuid, text) to anon, authenticated;
grant execute on function public.verify_portal_passcode(uuid, text) to anon, authenticated;


-- ----------------------------------------------------------------------------
-- 5. 存储桶：传送门背景图（公开读，访客可上传）
-- ----------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('portal-backdrops', 'portal-backdrops', true)
on conflict (id) do nothing;

drop policy if exists portal_backdrops_read on storage.objects;
create policy portal_backdrops_read on storage.objects
    for select to anon, authenticated
    using (bucket_id = 'portal-backdrops');

drop policy if exists portal_backdrops_write on storage.objects;
create policy portal_backdrops_write on storage.objects
    for insert to anon, authenticated
    with check (bucket_id = 'portal-backdrops');

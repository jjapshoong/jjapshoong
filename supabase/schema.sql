-- JJAPSHOONG 익명 질문 사이트 — Supabase 스키마
-- Supabase 대시보드 > SQL Editor에 전체를 붙여넣고 한 번 실행하세요.
-- 테이블 직접 접근은 막고(RLS + 정책 없음), 아래 RPC 함수로만 접근합니다.

create extension if not exists pgcrypto;

create table if not exists public.settings (
  id int primary key check (id = 1),
  room_title text not null default 'JJAPSHOONG',
  intro text not null default '자유롭게 질문을 남겨주세요!',
  profile_data text,
  bg_data text,
  bgm_url text,
  bgm_data text,
  views bigint not null default 0,
  admin_hash text
);

create table if not exists public.questions (
  id uuid primary key default gen_random_uuid(),
  body text not null default '',
  photo_data text,
  created_at timestamptz not null default now()
);

create table if not exists public.answers (
  id uuid primary key default gen_random_uuid(),
  question_id uuid not null references public.questions(id) on delete cascade,
  body text not null,
  photo_data text,
  created_at timestamptz not null default now()
);

create table if not exists public.admin_sessions (
  token_hash text primary key,
  expires_at timestamptz not null
);

insert into public.settings (id, room_title, intro)
values (1, 'JJAPSHOONG', '자유롭게 질문을 남겨주세요!')
on conflict (id) do nothing;

alter table public.settings enable row level security;
alter table public.questions enable row level security;
alter table public.answers enable row level security;
alter table public.admin_sessions enable row level security;

revoke all on public.settings, public.questions, public.answers, public.admin_sessions
  from public, anon, authenticated;

-- ---------- 내부 헬퍼 ----------

create or replace function public.jjap_check_admin(p_token text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if p_token is null or length(p_token) < 32 then
    raise exception '관리자 로그인이 필요합니다.';
  end if;
  delete from public.admin_sessions where expires_at <= now();
  if not exists (
    select 1 from public.admin_sessions
    where token_hash = encode(digest(p_token, 'sha256'), 'hex')
      and expires_at > now()
  ) then
    raise exception '관리자 로그인이 만료됐어요. 다시 로그인해 주세요.';
  end if;
end;
$$;

create or replace function public.jjap_new_session()
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_token text := encode(gen_random_bytes(32), 'hex');
begin
  delete from public.admin_sessions where expires_at <= now();
  insert into public.admin_sessions (token_hash, expires_at)
  values (encode(digest(v_token, 'sha256'), 'hex'), now() + interval '30 days');
  return v_token;
end;
$$;

create or replace function public.jjap_valid_image(p_data text)
returns boolean
language sql
immutable
set search_path = public, extensions
as $$
  select p_data is not null
     and ((length(p_data) <= 7500000
           and p_data ~ '^data:image/(png|jpeg|gif|webp);base64,[A-Za-z0-9+/=]+$')
       or (length(p_data) <= 14000000
           and p_data ~ '^data:video/(mp4|webm|quicktime);base64,[A-Za-z0-9+/=]+$'));
$$;

revoke execute on function public.jjap_check_admin(text),
  public.jjap_new_session(), public.jjap_valid_image(text)
  from public, anon, authenticated;

-- ---------- 공개 RPC ----------

create or replace function public.get_state()
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_settings public.settings%rowtype;
  v_questions jsonb;
begin
  select * into v_settings from public.settings where id = 1;

  select coalesce(jsonb_agg(q order by q_created), '[]'::jsonb)
    into v_questions
  from (
    select
      qq.created_at as q_created,
      jsonb_build_object(
        'id', qq.id,
        'body', qq.body,
        'photo_data', qq.photo_data,
        'created_at', qq.created_at,
        'answers', coalesce((
          select jsonb_agg(
                   jsonb_build_object('id', a.id, 'body', a.body, 'photo_data', a.photo_data, 'created_at', a.created_at)
                   order by a.created_at)
          from public.answers a
          where a.question_id = qq.id
        ), '[]'::jsonb)
      ) as q
    from public.questions qq
  ) sub;

  return jsonb_build_object(
    'settings', jsonb_build_object(
      'room_title', v_settings.room_title,
      'intro', v_settings.intro,
      'profile_data', v_settings.profile_data,
      'bg_data', v_settings.bg_data,
      'bgm_url', v_settings.bgm_url,
      'bgm_data', null,
      'views', v_settings.views
    ),
    'admin_is_set', v_settings.admin_hash is not null,
    'questions', v_questions,
    'counts', jsonb_build_object(
      'views', v_settings.views,
      'questions', (select count(*) from public.questions),
      'answers', (select count(*) from public.answers)
    )
  );
end;
$$;

create or replace function public.increment_view()
returns bigint
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_views bigint;
begin
  update public.settings set views = views + 1 where id = 1
  returning views into v_views;
  return v_views;
end;
$$;

create or replace function public.post_question(p_body text, p_photo text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_body text := coalesce(btrim(p_body), '');
  v_row public.questions%rowtype;
begin
  if length(v_body) > 1000 then
    raise exception '질문은 1000자까지 쓸 수 있어요.';
  end if;
  if v_body = '' and p_photo is null then
    raise exception '질문을 입력하거나 사진을 첨부해 주세요.';
  end if;
  if p_photo is not null and not public.jjap_valid_image(p_photo) then
    raise exception '사진 형식이 올바르지 않거나 너무 커요.';
  end if;
  if exists (select 1 from public.questions where created_at > now() - interval '2 seconds') then
    raise exception '잠시 후 다시 시도해 주세요.';
  end if;
  insert into public.questions (body, photo_data)
  values (v_body, p_photo)
  returning * into v_row;
  return jsonb_build_object(
    'id', v_row.id, 'body', v_row.body,
    'photo_data', v_row.photo_data, 'created_at', v_row.created_at,
    'answers', '[]'::jsonb
  );
end;
$$;

create or replace function public.verify_admin(p_token text)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform public.jjap_check_admin(p_token);
  return true;
exception when others then
  return false;
end;
$$;

-- ---------- 관리자 RPC ----------

create or replace function public.admin_setup(p_password text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if p_password is null or length(p_password) < 4 then
    raise exception '비밀번호는 4자 이상으로 정해 주세요.';
  end if;
  update public.settings
     set admin_hash = crypt(p_password, gen_salt('bf'))
   where id = 1 and admin_hash is null;
  if not found then
    raise exception '관리자 비밀번호가 이미 설정돼 있어요.';
  end if;
  return public.jjap_new_session();
end;
$$;

create or replace function public.admin_login(p_password text)
returns text
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_hash text;
begin
  select admin_hash into v_hash from public.settings where id = 1;
  if v_hash is null then
    raise exception '관리자 비밀번호가 아직 설정되지 않았어요.';
  end if;
  if p_password is null or crypt(p_password, v_hash) <> v_hash then
    raise exception '비밀번호가 맞지 않아요.';
  end if;
  return public.jjap_new_session();
end;
$$;

create or replace function public.admin_logout(p_token text)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  if p_token is not null then
    delete from public.admin_sessions
     where token_hash = encode(digest(p_token, 'sha256'), 'hex');
  end if;
end;
$$;

create or replace function public.add_answer(p_token text, p_question_id uuid, p_body text, p_photo text default null)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_body text := coalesce(btrim(p_body), '');
  v_row public.answers%rowtype;
begin
  perform public.jjap_check_admin(p_token);
  if v_body = '' and p_photo is null then
    raise exception '답변을 입력하거나 사진을 첨부해 주세요.';
  end if;
  if p_photo is not null and not public.jjap_valid_image(p_photo) then
    raise exception '사진 형식이 올바르지 않거나 너무 커요.';
  end if;
  if length(v_body) > 1000 then
    raise exception '답변은 1000자까지 쓸 수 있어요.';
  end if;
  if not exists (select 1 from public.questions where id = p_question_id) then
    raise exception '질문을 찾을 수 없어요.';
  end if;
  insert into public.answers (question_id, body, photo_data)
  values (p_question_id, v_body, p_photo)
  returning * into v_row;
  return jsonb_build_object('id', v_row.id, 'body', v_row.body, 'photo_data', v_row.photo_data, 'created_at', v_row.created_at);
end;
$$;

create or replace function public.delete_question(p_token text, p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform public.jjap_check_admin(p_token);
  delete from public.questions where id = p_id;
end;
$$;

create or replace function public.delete_answer(p_token text, p_id uuid)
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
begin
  perform public.jjap_check_admin(p_token);
  delete from public.answers where id = p_id;
end;
$$;

-- p_profile_data / p_bg_data: null = 그대로, '' = 지우기(기본값), 그 외 = 새 이미지
create or replace function public.update_custom(
  p_token text,
  p_room_title text,
  p_intro text,
  p_profile_data text,
  p_bg_data text,
  p_bgm_url text default null,
  p_bgm_data text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_title text := coalesce(btrim(p_room_title), '');
  v_intro text := coalesce(btrim(p_intro), '');
  v_settings public.settings%rowtype;
begin
  perform public.jjap_check_admin(p_token);
  if v_title = '' or length(v_title) > 50 then
    raise exception '방 이름은 1~50자로 정해 주세요.';
  end if;
  if length(v_intro) > 200 then
    raise exception '소개는 200자까지 쓸 수 있어요.';
  end if;
  if p_profile_data is not null and p_profile_data <> ''
     and not public.jjap_valid_image(p_profile_data) then
    raise exception '프로필 사진 형식이 올바르지 않거나 너무 커요.';
  end if;
  if p_bg_data is not null and p_bg_data <> ''
     and not public.jjap_valid_image(p_bg_data) then
    raise exception '배경 사진 형식이 올바르지 않거나 너무 커요.';
  end if;

  if p_bgm_url is not null and btrim(p_bgm_url) <> ''
     and (length(p_bgm_url) > 300
          or btrim(p_bgm_url) !~* '^https?://(www\.|m\.|music\.)?(youtube\.com|youtu\.be)/') then
    raise exception '배경음은 유튜브 링크만 넣을 수 있어요.';
  end if;

  if p_bgm_data is not null and p_bgm_data <> ''
     and (length(p_bgm_data) > 7500000
          or p_bgm_data !~ '^data:audio/(mpeg|mp4|x-m4a|ogg|wav|webm);base64,') then
    raise exception '배경음 파일은 mp3·m4a·ogg·wav 5MB 이하만 넣을 수 있어요.';
  end if;

  update public.settings
     set room_title = v_title,
         intro = v_intro,
         profile_data = case
           when p_profile_data is null then profile_data
           when p_profile_data = '' then null
           else p_profile_data end,
         bg_data = case
           when p_bg_data is null then bg_data
           when p_bg_data = '' then null
           else p_bg_data end,
         bgm_url = case
           when p_bgm_url is null then bgm_url
           when btrim(p_bgm_url) = '' then null
           else btrim(p_bgm_url) end,
         bgm_data = case
           when p_bgm_data is null then bgm_data
           when p_bgm_data = '' then null
           else p_bgm_data end
   where id = 1
  returning * into v_settings;

  return jsonb_build_object(
    'room_title', v_settings.room_title,
    'intro', v_settings.intro,
    'profile_data', v_settings.profile_data,
    'bg_data', v_settings.bg_data,
    'bgm_url', v_settings.bgm_url,
    'bgm_data', v_settings.bgm_data,
    'views', v_settings.views
  );
end;
$$;

create or replace function public.get_bgm()
returns text
language sql
security definer
set search_path = public, extensions
as $$ select bgm_data from public.settings where id = 1 $$;

-- ---------- 실행 권한 ----------

revoke execute on function
  public.get_state(), public.get_bgm(), public.increment_view(),
  public.post_question(text, text), public.verify_admin(text),
  public.admin_setup(text), public.admin_login(text), public.admin_logout(text),
  public.add_answer(text, uuid, text, text),
  public.delete_question(text, uuid), public.delete_answer(text, uuid),
  public.update_custom(text, text, text, text, text, text, text)
  from public;

grant execute on function
  public.get_state(), public.get_bgm(), public.increment_view(),
  public.post_question(text, text), public.verify_admin(text),
  public.admin_setup(text), public.admin_login(text), public.admin_logout(text),
  public.add_answer(text, uuid, text, text),
  public.delete_question(text, uuid), public.delete_answer(text, uuid),
  public.update_custom(text, text, text, text, text, text, text)
  to anon, authenticated;

alter table public.settings add column if not exists bgm_data text;
drop function if exists public.update_custom(text, text, text, text, text, text);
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
      'bgm_data', v_settings.bgm_data,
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
revoke execute on function public.update_custom(text, text, text, text, text, text, text) from public;
grant execute on function public.update_custom(text, text, text, text, text, text, text) to anon, authenticated;
select column_name from information_schema.columns where table_schema='public' and table_name='settings' and column_name='bgm_data';
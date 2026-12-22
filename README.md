# JJAPSHOONG

익명 질문을 받고 방장이 답변하는 채팅형 익명 질문 사이트예요.
GitHub Pages(화면) + Supabase 무료 백엔드(질문·답변·관리자·이미지 저장)로 동작해요.

## 구성

- `index.html` — 화면 전체 (CSS/JS 포함)
- `config.js` — Supabase 주소와 anon 키를 넣는 곳
- `assets.js` — 기본 프사와 카메라 아이콘 (base64로 내장)
- `supabase/schema.sql` — Supabase에 한 번 실행할 DB 스키마
- `.github/workflows/pages.yml` — main에 푸시하면 GitHub Pages로 자동 배포

## 처음 설정하기

1. **Supabase 프로젝트 만들기**
   - supabase.com에서 무료 프로젝트를 만들어요.
   - 왼쪽 메뉴 **SQL Editor**에 `supabase/schema.sql` 전체를 붙여넣고 실행해요.
   - **Project Settings > API**에서 Project URL과 anon public 키를 복사해요.
2. **config.js 채우기**
   - `__SUPABASE_URL__` 자리에 Project URL, `__SUPABASE_ANON_KEY__` 자리에 anon 키를 넣어요.
   - anon 키는 공개돼도 되는 키예요. 테이블 직접 접근은 막혀 있고, 정해진 함수(RPC)로만 접근할 수 있어요.
   - service_role 키는 절대 넣지 마세요.
3. **GitHub Pages 켜기**
   - 저장소 **Settings > Pages > Build and deployment**에서 Source를 **GitHub Actions**로 골라요.
   - main 브랜치에 푸시하면 자동으로 배포돼요.
4. **관리자 비밀번호 설정 (공유 전에 꼭!)**
   - 배포된 링크를 열고 햄버거 메뉴 > 로그인을 눌러 관리자 비밀번호를 먼저 설정해요.
   - 설정 전에는 먼저 들어온 사람이 관리자가 될 수 있으니, 링크를 공유하기 전에 반드시 설정하세요.

## 기능

- 게스트: 익명 질문(사진 첨부 가능), 답변 구경
- 방장(관리자 로그인): 질문마다 답변 여러 개, 질문/답변 삭제, 커스텀(프사·방 이름·소개·배경화면, GIF 가능)
- 햄버거 메뉴에서 조회수/질문/답변 통계 확인

## 참고

- 사진·GIF는 5MB 이하만 올릴 수 있어요.
- Supabase 무료 프로젝트는 오래 안 쓰면 일시정지될 수 있어요. 그때는 Supabase 대시보드에서 다시 켜면 돼요.
- 질문 데이터는 Supabase에 저장돼요. GitHub 저장소에는 코드만 있어요.

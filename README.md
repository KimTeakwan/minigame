# 미니게임천국 — AI 미니게임 플랫폼

AI로 만든 HTML 미니게임을 누구나 올리고, 회원들이 플레이·좋아요·댓글·리더보드로 즐기는 사이트예요.

- 화면: Next.js 16 (App Router) + Tailwind CSS
- DB·로그인: Supabase (이메일, 카카오, 구글)
- 게임 파일 저장: Cloudflare R2
- 자동 검수: `scripts/review-worker.mjs`

---

## 처음 실행하기

### 1. 패키지 설치

터미널에서 이 폴더로 이동한 뒤:

```bash
npm install
```

Node.js 20 이상이 필요해요 (`node -v`로 확인).

### 2. Supabase 프로젝트 만들기

1. https://supabase.com 에서 새 프로젝트를 만들어요 (지역은 Northeast Asia (Seoul) 추천). 이때 정한 **DB 비밀번호**를 적어둬요.
2. DB 테이블은 GitHub에 올리면 자동으로 만들어져요 (아래 "GitHub ↔ Supabase 연동"). 연동 없이 직접 만들려면
   **SQL Editor**에 `supabase/migrations/20261107000000_init.sql` 내용을 붙여 넣고 **Run** 해도 돼요. 둘 중 하나만 하세요.
3. **Project Settings > API**에서 아래 값을 복사해둬요.
   - Project URL → `NEXT_PUBLIC_SUPABASE_URL`
   - anon public key → `NEXT_PUBLIC_SUPABASE_ANON_KEY`
   - service_role key → `SUPABASE_SERVICE_ROLE_KEY` (비밀! 검수 워커만 써요)

### GitHub ↔ Supabase 연동 (DB 자동 반영)

`main` 브랜치에 `supabase/migrations/` 파일이 바뀌어 올라오면, GitHub Actions(`.github/workflows/supabase-deploy.yml`)가
Supabase 프로젝트에 자동으로 적용해요. 처음 한 번 아래 3개를 GitHub 저장소에 넣어주세요.

GitHub 저장소 > **Settings > Secrets and variables > Actions > New repository secret**

| 이름 | 값 |
| --- | --- |
| `SUPABASE_ACCESS_TOKEN` | https://supabase.com/dashboard/account/tokens 에서 "Generate new token" |
| `SUPABASE_PROJECT_ID` | 프로젝트 주소 `https://<이 부분>.supabase.co` |
| `SUPABASE_DB_PASSWORD` | 프로젝트 만들 때 정한 DB 비밀번호 |

넣은 뒤 저장소의 **Actions** 탭 > "Supabase DB 배포" > **Run workflow**를 누르면 첫 테이블이 만들어져요.
초록 체크가 뜨면 Supabase **Table Editor**에서 games, profiles 같은 테이블이 보여요.

DB를 바꿀 땐 이미 적용된 파일을 고치지 말고 `supabase/migrations/`에 새 파일을 추가해요
(파일 이름은 `20261201000000_add_something.sql`처럼 날짜시간_설명).

### 3. 로그인 설정 (Supabase > Authentication)

- **URL Configuration**
  - Site URL: `http://localhost:3000` (배포 후엔 실제 주소)
  - Redirect URLs에 `http://localhost:3000/auth/callback` 추가
- **Providers**
  - Email: 켜져 있으면 돼요
  - Kakao: [Kakao Developers](https://developers.kakao.com)에서 앱을 만들고, REST API 키와 Client Secret을 넣어요.
    카카오 쪽 Redirect URI에는 `https://<프로젝트ID>.supabase.co/auth/v1/callback`을 등록해요.
    자세한 순서: https://supabase.com/docs/guides/auth/social-login/auth-kakao
  - Google: Google Cloud Console에서 OAuth 클라이언트를 만들고 같은 방식으로 넣어요.

### 4. Cloudflare R2 (게임 파일 저장소)

1. Cloudflare 대시보드 > R2에서 버킷을 만들어요 (예: `minigame-games`).
2. **R2 > Manage API Tokens**에서 "Object Read & Write" 토큰을 만들고 Account ID, Access Key ID, Secret Access Key를 복사해요.
3. 버킷 **Settings > Public access**에서 공개 주소를 연결해요.
   - 테스트할 땐 r2.dev 주소, 운영할 땐 `play.내도메인.com` 같은 **메인 사이트와 다른 도메인**을 연결하세요.
   - 이 주소가 `NEXT_PUBLIC_GAME_ORIGIN`이에요. 게임이 다른 도메인에서 돌아야 로그인 정보가 안전해요.
4. 버킷 **Settings > CORS policy**에 아래를 넣어요 (브라우저가 R2에 바로 업로드하기 때문이에요).

```json
[
  {
    "AllowedOrigins": ["http://localhost:3000", "https://내도메인.com"],
    "AllowedMethods": ["PUT", "GET"],
    "AllowedHeaders": ["Content-Type"],
    "MaxAgeSeconds": 3600
  }
]
```

### 5. 환경 변수

`.env.example`을 복사해서 `.env.local`로 이름을 바꾸고, 위에서 복사한 값을 채워요.

### 6. 실행

```bash
npm run dev
```

http://localhost:3000 을 열면 로그인 화면이 나와요. 가입하고 닉네임을 정하면 시작이에요.

### 7. 관리자 계정 만들기

가입한 뒤 Supabase SQL Editor에서:

```sql
update public.profiles set role = 'admin' where nickname = '내닉네임';
```

다시 접속하면 위쪽 메뉴에 "관리자"가 생겨요.

### 8. 게임 올려서 공개해보기

1. 사이트에서 "게임 올리기"로 zip(안에 index.html) 또는 HTML 파일을 올려요.
2. 터미널에서 검수 워커를 돌려요.

```bash
npm run worker            # 대기 중인 업로드를 한 번 처리
npm run worker -- --watch # 30초마다 계속 확인
```

3. 통과하면 홈의 "최신 게임"에 바로 올라와요. 실패하면 알림으로 사유가 가요.

**검수 자동화 (GitHub Actions)**

`.github/workflows/review-worker.yml`이 10분마다, 그리고 '공식 게임 올리기'가 끝난 직후에 `npm run worker`와 같은 일을 해요. 내 컴퓨터가 꺼져 있어도 돌아요.
저장소 Settings > Secrets and variables > Actions > **Secrets** 탭 > New repository secret으로 아래 6개를 넣으면 시작돼요 (값은 `.env.local`과 같아요. 9번 '공식 게임'과 겹치는 건 한 번만 넣으면 돼요).

| 이름 | 값 |
| --- | --- |
| `NEXT_PUBLIC_SUPABASE_URL` | `.env.local`과 같은 값 |
| `SUPABASE_SERVICE_ROLE_KEY` | `.env.local`과 같은 값 (검수 워커만 써요) |
| `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_BUCKET` | `.env.local`과 같은 값 |

값이 없으면 실패로 표시하지 않고 건너뛰어요. 이때 Actions 실행 화면에 "설정이 아직 없어서 검수를 건너뛰어요" 경고가 떠요.

### 9. 공식 게임 (에이전트가 만들어요)

운영팀 에이전트가 매일 게임 1개를 만들어 GitHub PR로 올려요. PR에서 플레이해보고 **Merge**하면 공식 계정으로 사이트에 올라가요.
자세한 흐름과 게임 규칙은 [`games/README.md`](games/README.md)에 있어요.

**한 번만 설정하면 돼요 (사이트 설정 1~6번을 마친 뒤)**

1. **공식 계정 만들기**: 사이트에서 새 이메일로 가입하고, 닉네임(예: `노라라 공식`)과 나이 확인까지 마쳐요.
2. **공식 표시 켜기**: Supabase SQL Editor에서:
   ```sql
   update public.profiles set is_official = true where nickname = '노라라 공식';
   ```
3. **GitHub에 값 넣기**: 저장소 Settings > Secrets and variables > Actions > **Secrets** 탭 > New repository secret으로 아래 9개를 넣어요.

   | 이름 | 값 |
   | --- | --- |
   | `NEXT_PUBLIC_SUPABASE_URL` | `.env.local`과 같은 값 |
   | `NEXT_PUBLIC_SUPABASE_ANON_KEY` | `.env.local`과 같은 값 |
   | `OFFICIAL_ACCOUNT_EMAIL` | 1번에서 가입한 이메일 |
   | `OFFICIAL_ACCOUNT_PASSWORD` | 그 계정 비밀번호 |
   | `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_BUCKET` | `.env.local`과 같은 값 |
   | `NEXT_PUBLIC_GAME_ORIGIN` | `.env.local`과 같은 값 |

4. Actions 탭 > **공식 게임 올리기** > Run workflow로 한 번 돌려봐요. 이미 합쳐진 게임이 있으면 이때 올라가요.

설정 전에 게임 PR을 합쳐도 괜찮아요. 값이 없으면 업로드만 건너뛰고, 설정한 뒤 다음 실행 때 한꺼번에 올려요.
올라간 게임은 다른 업로드와 똑같이 검수 워커(`npm run worker`)를 거쳐 공개돼요.

**게임에 의견 주기**
- 고칠 점: PR에 댓글로 적으면 다음 날 실행 때 고쳐서 같은 PR에 올려요.
- 마음에 안 들면: PR을 Close 해요. 비슷한 게임은 다시 만들지 않아요.
- 만들었으면 하는 게임: `games/IDEAS.md`의 "대기"에 한 줄로 적어요.
- 검토 안 한 게임 PR이 3개 이상 쌓이면 새 게임은 쉬어요.

### 10. 접속자 수와 멀티플레이

- **접속자 수**: 게임 화면을 보고 있는 사람 수예요. 플레이 화면이 30초마다 알려주고, 75초 동안 소식이 없으면 빠져요. 따로 설정할 건 없어요.
- **멀티플레이**: 업로드할 때 "멀티 게임"을 켠 게임은 같은 게임을 하는 사람들이 방(2~8명)에 모여 같이 해요. 실시간 메시지는 Supabase Realtime으로 오가요.

**한 번만 설정하면 돼요**
1. Supabase 대시보드 > **Realtime** > **Settings**에서 **Allow public access**를 꺼요. 그래야 방에 들어온 사람만 그 방 메시지를 주고받을 수 있어요 (권한 규칙은 DB 마이그레이션에 들어 있어요).

**요금제 한도** (Supabase Realtime)

| | 무료 | Pro ($25/월) |
| --- | --- | --- |
| 동시 연결 (멀티 방에 있는 사람) | 200명 | 500명 (넘으면 1,000명당 $10) |
| 초당 메시지 | 100개 | 500개 |

멀티 게임 한 방(4명)이 1초에 4번씩 주고받으면 받는 쪽까지 합쳐 초당 수십 개를 써요. 무료로는 동시에 몇 개 방만 돌릴 수 있으니, 멀티 이용자가 늘면 Pro로 올려요. 접속자 수 표시는 Realtime을 쓰지 않아서 이 한도와 상관없어요.

**멀티 게임 미리보기**: `games/_preview/multi.html?game=<게임 폴더>&players=2`를 브라우저로 열면 한 화면에서 두 명으로 해볼 수 있어요.

---

## 폴더 구조

```
app/                   화면 (주소 = 폴더 이름)
  page.tsx             홈 (인기·최신 게임)
  games/[id]/          게임 플레이 페이지
  upload/              게임 올리기
  users/[nickname]/    업로더 프로필
  search/              검색·전체 목록 (인기순/최신순/좋아요순)
  notifications/       알림
  admin/               관리자 (신고·저작권 신고·유저·카테고리)
  copyright/           권리자 전용 저작권 침해 신고 (로그인 없이 접수)
  login/, onboarding/  가입·로그인, 닉네임·만 14세 확인
  api/upload/          업로드 주소 발급, 업로드 완료 처리
components/            화면 조각 (게임 카드, 헤더, 업로드 폼 등)
lib/                   Supabase·R2 연결, 상수, 멀티 중계(multiplayer.ts)
proxy.ts               로그인 안 한 사람을 로그인 화면으로 보내요
public/sdk.js          게임 SDK (점수 보내기, 멀티플레이)
games/                 공식 게임 (에이전트 제작, 규칙은 games/README.md), 멀티 미리보기(_preview/)
scripts/review-worker.mjs        자동 검수 워커
scripts/check-game.mjs           공식 게임 브라우저 검사
scripts/publish-official-games.mjs  합쳐진 공식 게임을 사이트에 올리기
scripts/lib/game-rules.mjs       검사 규칙 (위 세 스크립트가 같이 써요)
supabase/migrations/   DB 테이블·권한·함수 (GitHub에 올리면 자동 적용)
.github/workflows/     GitHub Actions (Supabase DB 자동 배포, 공식 게임 올리기)
.claude/               게임 스튜디오 에이전트(agents/)와 매일 루틴(routines/)
```

## 운영 규칙 숫자 바꾸기

| 규칙 | 지금 값 | 바꾸는 곳 |
| --- | --- | --- |
| 게임 파일 용량 | 50MB | `lib/constants.ts` |
| 하루 업로드 | 5개 (공식 계정·관리자는 제한 없음) | `lib/constants.ts` + DB 함수 `create_game_upload` |
| 신고 자동 비공개 | 서로 다른 100명 | DB 함수 `on_report_created` (`20261222170000_report_hide_threshold_100.sql`) |
| 계정 제재 | 1회 경고 / 2회 7일 정지 / 3회 영구 | DB 함수 `apply_strike` |
| 접속 중 판단 | 마지막 소식 75초 이내 (30초마다 알림) | DB 함수 `live_cutoff` + `components/game/GamePlayer.tsx`의 `HEARTBEAT_MS` |
| 멀티 메시지 제한 | 2KB, 1초에 10개 | `lib/multiplayer.ts` + `games/_preview/multi.html` |
| 멀티 방 인원 | 2~8명 | DB 마이그레이션의 `games_max_players_check` + `set_game_multiplayer` |

DB 함수의 숫자를 바꿀 땐 `supabase/migrations/`에 새 파일을 만들고, 첫 마이그레이션에서 그 함수를 복사해
숫자만 고친 `create or replace function ...`을 넣어서 올리면 돼요.

---

## 아직 없는 것 (다음 단계)

- **실제 실행 테스트와 썸네일 자동 캡처**: 지금 워커는 파일·코드 검사만 해요. Playwright로 게임을 켜보고 화면을 캡처하는 단계를 `scripts/review-worker.mjs`의 `processOne`에 추가하면 돼요.
- **워커 상시 실행**: 지금은 GitHub Actions가 10분마다 돌려요 (위 '검수 자동화'). 업로드가 많아져서 바로 공개돼야 하면 Railway·Fly.io 같은 곳에 올려서 `--watch`로 계속 돌려요.
- **권리자에게 메일 보내기**: 저작권 신고 접수·재게시 예정일 통보 메일은 아직 직접 보내야 해요 (Resend 같은 메일 서비스를 붙일 자리).
- **버킷 분리 (설정만 남았어요)**: R2에 공개 접근을 켜지 않은 버킷을 하나 만들고, 그 이름을 `R2_UPLOAD_BUCKET`으로 Vercel 환경 변수와 GitHub Secrets에 넣어요. 새 버킷에도 같은 CORS 설정(PUT 허용)을 하고, R2 토큰에 새 버킷 권한을 줘요. 그 전에는 검사 전 파일(`uploads/`)이 주소를 알면 열려요.
- **업로드 즉시 검수 (설정만 남았어요)**: GitHub에서 이 저장소만 대상으로 Actions 'Read and write' 권한의 fine-grained 토큰을 만들어 Vercel 환경 변수 `GITHUB_DISPATCH_TOKEN`에 넣어요. 없으면 GitHub 예약 실행을 기다려요 (10분 예약이지만 실제로는 몇 시간 늦기도 해요).
- **광고**: `components/AdSlot.tsx` 자리에 애드센스 코드를 넣어요.
- **약관**: `app/legal/[slug]/page.tsx`의 이용약관·개인정보처리방침·콘텐츠 정책·신고 접수 담당자 내용. 특히 만 14세 확인과 저작권 신고 절차는 전문가 검토를 받으세요.
- **사이트 이름**: `[사이트 이름]`을 검색해서 바꿔요.

## 배포 (Vercel)

1. 이 폴더를 GitHub에 올리고 Vercel에서 import 해요.
2. Vercel 프로젝트 설정 > Environment Variables에 `.env.local`의 값을 넣어요 (`SUPABASE_SERVICE_ROLE_KEY`는 워커만 쓰니 넣지 않아도 돼요).
3. Supabase Site URL·Redirect URL, R2 CORS의 주소를 실제 도메인으로 바꿔요.

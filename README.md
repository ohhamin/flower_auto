# FlowerAuto

안드로이드 전용 꽃 주문 메시지 수집·AI 분류·주문 관리 앱 (v0.3.0 MVP).

## 1. 목표와 범위
- 카카오톡/문자 앱의 신규 알림을 사용자 동의로 수집한다. 실제 채팅 DB나 과거 문자 DB를 직접 읽지 않는다.
- 발신자/채널/대화방 기준으로 원문을 내부 그룹화한다. 전체 메시지 목록은 UI에서 제공하지 않으며 주문 원본만 주문현황에서 표시한다.
- 기본 전체 AI 분석, 선택적 보수적 로컬 필터링, 분할 메시지 대기 60초.
- 제품, 가격, 주문요청일, 주문요청시간, 장소, 리본메시지, 비고 추출.
- 신규 주문은 주문대기, 필수 정보 누락/불확실은 확인필요, 변경/취소는 사용자 확인 후 적용.
- 주문현황에서 수동 메시지 붙여넣기 가능.
- 주문 홈페이지 로그인 및 등록은 **미구현**. 주문하기 버튼은 안내만 표시하며 성공 처리하지 않는다.
- 별도 서버 없음. OpenAI API 호출 시에만 외부 통신. 추후 AWS Lambda 등의 API 프록시를 적용할 수 있다.

## 2. 기술 구성
| 영역 | 기술 |
| --- | --- |
| UI | Flutter Material 3, 한국어, 시스템 라이트/다크, 17~18sp 본문 |
| 네이티브 | Kotlin, NotificationListenerService |
| 저장 | SQLiteOpenHelper, WAL, 앱 전용 내부 저장소 |
| 암호화 | Android Keystore AES-256/GCM, API 키·꽃 주문 사이트 계정 및 원문·발신자·주문 JSON 필드 암호화 |
| 분석 | WorkManager, HTTPS Chat Completions JSON mode |
| 브리지 | MethodChannel flowerauto/native |
| 최소 OS | Android 9 이상(API 28), 실제 최신 기기 검증 필요 |

## 3. 설치/빌드
Flutter 3.44.0 SDK, Android SDK, JDK 17, bash, Python 3이 필요하다. Android 스캐폴드 및 Gradle wrapper는 Flutter SDK 버전에 맞추기 위해 생성 스크립트로 구성한다. 커스텀 Android 소스는 native/android에 있으며 생성된 android 폴더는 gitignore 처리한다. 직접 수정은 native/android에 적용한다.

~~~bash
git clone https://github.com/ohhamin/flower_auto.git
cd flower_auto
bash scripts/bootstrap_android.sh
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
# 연결된 안드로이드 실기기에 설치
adb install -r build/app/outputs/flutter-apk/app-debug.apk
~~~

GitHub Actions의 FlowerAuto Android 워크플로가 master/main push 및 수동 실행에 대해 분석, 테스트, debug APK 빌드를 수행한다. 성공하면 Artifacts의 FlowerAuto-debug ZIP에서 APK를 받을 수 있다. debug 서명이며 배포용 release signing은 미설정. 다른 CI 실행에서 생성한 debug keystore가 달라지면 기존 APK 위에 설치하지 못할 수 있다(앱 삭제 시 로컬 데이터와 키가 사라지므로 주의).

## 4. 처음 사용하기
1. 앱 실행 후 설정 > 알림 접근 권한에서 FlowerAuto 허용. Android 버전에 따라 직접 설치 앱의 제한된 설정 허용이 필요할 수 있다.
2. 카카오톡/문자 알림 내용 표시를 활성화한다.
3. OpenAI API 설정에서 별도 API 프로젝트 키 및 모델 ID를 입력한다. Plus 구독과 API 결제는 별도이다. 기본 모델은 gpt-4.1-mini이며 계정에서 사용 가능해야 한다.
4. 고객 데이터 처리 권한 및 외부 전송 근거 확인 후 외부 AI 전송 동의, AI 자동 분석 활성화. 첫 설치 시 AI와 외부 전송은 OFF로 안전하게 시작한다.
5. 주문현황 > 메시지 수동 추가로 가상의 테스트 주문 입력. 주문 카드 및 원본 확인.
6. 실제 카카오톡/문자 테스트를 거쳐 누락 여부 확인 후 업무에 사용한다.

## 5. 화면
- 대시보드: 오늘 등록 신규 주문, 전체 주문대기/확인필요/변경·취소 확인, 오늘 수집·처리율, 채널별 수신, 전체 미분석·실패, 최근 7일 수신 추이, 알림 권한·AI 상태·최근 수집·당일 토큰. DB 직접 집계(한국시간), 삭제된 원문은 집계 제외. 전체 메시지 목록은 노출하지 않는다.
- 주문현황: 주문대기/확인필요/변경·취소 확인 수, 상태 필터, 수동 입력 버튼, 7개 주문 항목, 원본 메시지(시간순, 발신자·채널 포함, 전문 복사 가능), 수정, 주문하기(미연동), 변경·취소 승인/반려. 기본 500개 주문, 더 보기 지원.
- 설정: 권한, 채널별 수집, API 키·모델, 외부 전송 동의, AI ON/OFF, 로컬 필터 OFF 기본, 분석 대기 60초(10~600초), 일반 원문 보관 7일(1~365일), 실패 재분석, 최근 31일 일별 토큰 사용량.

## 6. 수집과 그룹화
지원 패키지: com.kakao.talk, com.samsung.android.messaging, com.google.android.apps.messaging, com.android.mms, com.android.messaging.
MessagingStyle.messages 우선 사용(보낸 사람, 메시지, 시각), 없으면 EXTRA_BIG_TEXT / EXTRA_TEXT / EXTRA_TEXT_LINES 중 가장 긴 값을 선택한다. 그룹 summary는 중복 방지를 위해 제외한다. 수신 원문은 먼저 SQLite에 저장하고 그 후 작업을 예약한다.
- 그룹: source + 알림 shortcut/대화방 이름 + 발신자 식별값의 SHA-256. 동일 전화번호/이름이더라도 문자와 카톡은 자동 병합하지 않는다.
- 메시지 ID: 그룹, 시각, 내용 등의 SHA-256. MessagingStyle의 기존 메시지 재노출 중복을 줄인다. 알림 갱신/동일 내용 및 시각 충돌은 실기기 검증 필요.
- 수동 신규 메시지는 독립 그룹으로 등록.
- 동명이인, 단체방, 알림 메타데이터 변경은 동일인 식별을 완전히 보장하지 않는다.

## 7. 처리 흐름과 정합성
수신 -> 원본 저장(PENDING) -> 발신자별 60초 대기 -> 선택적 로컬 필터 -> AI 분류 -> 그룹/메시지 ID 검증 -> 주문/메시지 상태 원자적 커밋.
WorkManager는 15초 버킷으로 중복 예약을 줄이고 설정된 대기 시간 이후 실행한다. 15분 주기 복구 작업도 예약된다. 60초는 마지막 메시지 기준 최소 대기이며 OS 절전/Doze/네트워크에 의해 지연된다. 지속 수신 시 10분 경과한 그룹도 처리 대상으로 선정한다. 수동 입력은 즉시 작업 예약.
1회 API 요청에 최대 6개 그룹, 전체 최대 50개 미처리 메시지(오래된 수신 우선), 앞선 처리 메시지 최대 15개 및 기존 활성 주문 최대 10개를 참고로 보낸다. 그룹별 메시지 ID 전체 포함을 검증하며 여러 메시지로 주문 하나 또는 한 그룹에서 여러 주문을 표현할 수 있다.
AI 결과 유형: ORDER, CHANGE, CANCEL, UNCERTAIN, NOT_ORDER. 필수 항목(제품/가격/날짜/시간/장소/리본)이 누락되면 REVIEW. 리본 없음은 명시적 '없음'으로 처리. 비고는 선택. 요청일/시간은 배송·납품 희망일시 의미로 가정하며 수신일시는 별도 저장.
DB 트랜잭션으로 주문 생성과 상태 업데이트를 함께 적용. 오류 시 FAILED 및 지수 백오프(최대 5회 실패 후 수동 재분석), HTTP 400/401/403/404는 자동 재시도 중단, 응답에 ID가 없으면 완료 처리하지 않는다. 키 또는 동의가 없으면 PENDING 유지. 기존 주문 변경/취소는 CHANGE_REVIEW 카드에서 기존 주문을 사용자가 지정하고 승인해야 반영한다. 승인 전 자동 수정하지 않는다. 승인 후 변경·취소 원본도 기존 주문에 합친다. AI가 실제 근거로 지정한 이전 문맥 ID는 검증 후 원본에 추가하고 보존한다.
로컬 필터는 기본 OFF. ON이면 SMS 단독 인증번호 형식만 제외한다. 인증번호 등 비업무 개인정보는 외부 전송하지 않도록 실제 업무 환경에서 수집 채널과 동의 범위를 제한해야 한다.
AI의 분류 자체는 오판 가능성이 있으며 업무 데이터로 정확도/재현율 검증이 필수다. 메시지 의미상 중복 주문은 자동으로 완전히 방지하지 못한다.

## 8. 데이터 모델
| 테이블 | 주요 컬럼 |
| --- | --- |
| messages | id PK, grp, source, sender(암호화), body(암호화), ts, received, state, error, pinned, attempts, retry_at |
| orders | id PK, grp, data(암호화 JSON), status, created, updated |
| usage | day PK, input, output, calls |

메시지 상태: PENDING, FAILED, ORDER, NOT_ORDER.
주문 상태: WAITING, REVIEW, CHANGE_REVIEW, APPLIED, REJECTED, CANCELLED.
주문 JSON: product, price, date, time, place, ribbon, notes, sender, source, action, target, reason, message_ids, originals.
일반 처리 완료 원문은 설정 기간 이후 정리. 주문 연결 원문(pinned)과 실패/미분석 원문은 누락 방지를 위해 예외 보관. 주문 JSON에 해당 수신 원본을 스냅샷으로 저장한다. 별도 주문 삭제 및 보존 종료 정책은 추후 기능. DB v1→v2는 attempts/retry_at 및 인덱스를 추가하는 비파괴 마이그레이션.
DB는 앱 샌드박스에 있고 원문과 주문 필드는 AES-GCM 암호화한다. 전체 SQLite 파일 자체를 SQLCipher로 암호화한 것은 아니며 시각/상태/채널 등 메타데이터는 평문이다. Android 자동 백업 비활성화. 앱 삭제 또는 Keystore 손상 시 복구 불가. 백업/내보내기 미구현.

## 9. API 보안 및 비용
API 키는 설정에서 최초 입력하며 저장 후 다시 UI에 표시하지 않는다. Keystore 키로 AES/GCM 암호화해 SharedPreferences에 저장한다. APK/소스/로그에 키를 넣지 않는다. 기기에서 직접 호출하므로 실행 중 키 탈취 가능성을 배제할 수 없으며 OpenAI는 운영용 모바일 앱에서 서버 측 API 키 보관을 권장한다.
OpenAI 전송 주소는 https://api.openai.com/v1/chat/completions 고정. 서버에는 앱에서 선택한 메시지 및 관련 문맥이 전송되므로 완전 온디바이스 AI는 아니다. 모델 변경 가능. 사용량은 정상 응답의 usage로 집계하며 실제 청구와 차이가 있을 수 있다. 비용 제한/차단 및 상세 청구 검증은 아직 미구현. 초기에는 소량으로 검증하고 별도 프로젝트 키/예산 경보를 설정할 것. API 오류에 재시도가 발생하므로 운영 시 사용량 감시 필요.
추후 Analyzer 인터페이스를 Lambda/API Gateway 또는 다른 모델 어댑터로 교체할 수 있다. AWS 리소스는 이번 버전에 생성하지 않는다.

## 10. 한계와 실기기 검증
- 카카오톡 메시지 전문 100% 보장 불가: 무알림/읽고 있는 채팅방/알림 제한/장문 절단/이미지 및 파일은 수집 누락 가능.
- SMS/MMS/RCS도 **알림**만 수집. READ_SMS/RECEIVE_SMS 권한 기반 SMS DB 및 과거 메시지는 이번 버전에 없음.
- 절전, 강제 종료, 권한 취소, 재부팅, 알림 권한 제한, 네트워크 장애 시 작업 지연 또는 누락 가능.
- 5,000건/일 목표에 대한 실제 부하 측정 및 정확도 시험 미수행. AI 오분류·알림 누락·중복·비용 및 WorkManager 처리량 검증 필요.
- 필수 필드 의미 검증(날짜·시간·가격 형식은 검사), 주문 원본 범위의 실기기 검증, 개인정보 삭제/내보내기, 취소 복구, 비용 하드 리밋 보강 필요.
- 수집은 본인 또는 처리 권한이 있는 업무 메시지에 한정하며 타인의 메시지 무단 수집 금지.

### 검증 체크리스트
- [ ] 카카오톡 100/400/1000/3000자 및 다중 메시지, 알림 원문과 앱 표시 비교
- [ ] 삼성/구글 문자 앱 및 화면 꺼짐/절전/재부팅 상태
- [ ] 60초 분할 주문, 같은 발신자의 두 주문, 동명이인/단체방
- [ ] 주문 필수항목 누락, 변경/취소 승인 및 반려, 수동 입력
- [ ] API 401/429/500, 네트워크 끊김, JSON ID 누락, 중복 재시도
- [ ] 7일 만료 삭제 및 주문/실패 원본 유지
- [ ] 5,000건/일 부하, 모델별 분류 재현율, API 실제 청구
- [ ] 실제 꽃 주문 홈페이지 연동(2차)

## 11. 디렉터리
~~~text
lib/main.dart                 Flutter UI 및 MethodChannel
native/android/.../Store.kt   DB, 암호화, 설정, 트랜잭션
native/android/.../CaptureService.kt  알림 수집, 작업 스케줄링
native/android/.../AnalyzeWorker.kt   AI 요청, 검증, 재처리
native/android/.../MainActivity.kt   Flutter 네이티브 브리지
scripts/bootstrap_android.sh  Android 프로젝트 생성/오버레이
test/widget_test.dart          기본 표시 로직 테스트
.github/workflows/android.yml  CI 분석, 테스트, APK 생성
~~~

## 12. 다음 개발
1. 실기기 APK 설치 및 카카오톡 알림 수집 검증.
2. 테스트 주문으로 데이터 추출 검증, 필드 필수 여부 및 분할 대기 정책 조정.
3. 진단/재처리, 주문 원문 연결, 중복 방지, 개인정보 보관 정책 및 예산 제한 보강.
4. 주문 홈페이지 URL 및 실제 업무 흐름 확인 후 WebView 또는 허용된 API 연동. 실제 주문 전 사용자 승인, 중복 방지와 결과 검증 필수.
5. 운영 시 Lambda 경유 API 키 보호, 안정적 서명 및 배포 검토.

## 13. v0.2.0 점검 기록
- 첫 CI는 Flutter Material API deprecation 정보 진단 때문에 analyze에서 중단. SDK 3.44.0 고정 및 info 비치명 처리(오류/경고는 실패), 이후 재빌드.
- 전체 메시지 화면과 주기적 전체 그룹 조회 제거. 대시보드 SQL 집계와 주문 화면 원본 보기를 사용.
- 오래된 미처리 메시지 우선, API 요청당 총 50건, 실패 횟수/다음 시도 시각 저장, 수동 재분석으로 실패 초기화. 자동 재시도는 WorkManager 복구 주기에 따라 지연될 수 있음.
- 응답 ID 누락 및 상충 분류 거부, 이전 문맥 근거 ID 검증, 변경/취소 원문 병합, 날짜/시간/가격 검증 및 주문 ID 직접 조회.
- 이번 버전도 알림 누락 및 실기기 정확성/5,000건 부하 검증은 별도 필요.

## 14. v0.3.0 설정 및 보안 저장소
- 설정 > OpenAI API 키 및 모델에서 프로젝트 API 키를 입력/교체한다. 기존 키는 화면에 반환하지 않으며 빈칸은 유지. 삭제하면 자동 분석도 OFF.
- 설정 > API 연결 테스트: 저장된 실제 키와 모델로 기존 Chat Completions 분석기를 호출하여 가상 꽃 주문의 JSON 분류를 확인한다. 사용자 메시지 전송/실제 주문 생성 없음. 소량의 실제 API 요금이 발생하며 반환된 usage를 기록한다. 400/401/403/404/429 및 네트워크 오류를 안내한다.
- 설정 > 꽃 주문 사이트 > 사이트 아이디 / 비밀번호에서 계정 저장/교체/삭제. 기존 값은 표시하지 않으며 빈칸은 유지(최초 입력은 둘 다 필요). 서버 또는 GitHub에 저장하지 않는다.
- Flutter UI는 MethodChannel로 네이티브 LocalSecrets에 저장/삭제를 요청한다. 기존 Android Keystore AES-GCM 및 앱 전용 SharedPreferences 암호문 저장 방식을 재사용한다. flutter_secure_storage 패키지에 별도로 중복 저장하지 않는 이유는 앱 UI가 종료된 상태에서도 Kotlin WorkManager가 키를 읽어야 하기 때문이다. 기존 OpenAI 키와 DB 유지.
- OpenAiAnalyzer는 실제 요청마다 LocalSecrets.apiKey()로 복호화한 키를 HTTPS Authorization 헤더에만 사용한다. UI의 settings 응답에는 키/아이디/비밀번호 원문이 없으며 등록 여부만 반환한다.
- LocalSecrets.siteCredentials()는 후속 네이티브 사이트 로그인 어댑터가 읽을 전용 함수다. 실제 사이트 주소/로그인 규격이 아직 없어 네트워크 로그인은 미구현이며 임의 URL로 계정을 전송하지 않는다. 다음 단계에서 지정 HTTPS 사이트와 로그인 흐름을 확인해 연동한다.
- 이전 Android APK 컴파일 실패 원인: Notification.MessagingStyle.extractMessagingStyleFromNotification은 공개 SDK API가 아님. 공개 Message.getMessagesFromBundleArray(EXTRA_MESSAGES)와 EXTRA_IS_GROUP_CONVERSATION으로 교체.
- 모바일에서 OpenAI 키를 직접 사용할 때 런타임 탈취 위험은 남는다. 운영용으로는 서버리스 프록시 권장. 테스트용 키는 별도 제한된 프로젝트에 발급하고 GitHub/채팅에 입력하지 말 것.

## 15. v0.3.1 빌드 오류 수정
- Actions #3: Flutter 분석/테스트 성공 후 compileDebugKotlin 실패. Store.kt의 문자열·정수·Long이 혼합된 SQLite execSQL 바인딩 배열에서 Kotlin reified intersection type 추론 오류 5건 발생.
- 모든 execSQL 바인딩 배열에 명시적 arrayOf<Any?> 타입 지정. rawQuery의 String 배열은 유지. 스키마 및 데이터 변경 없음.

## 16. v0.4.0 주문자 및 매출 통계 / 고정 서명
- 보내는 사람(orderer)은 실제 화환 발송 명의 또는 업체명. 메시지 발신자(sender)와 별도. AI가 원문에서 추출하고 주문 수정에서 입력 가능. 누락 시 확인필요; 기존 주문은 수정에서 보완. 이름의 공백을 정규화해 동일 문자열끼리 통계 집계하며 동명이인 구분/별칭 통합은 미지원.
- 주문대기 카드의 매출 확정으로 실제 수령액과 입금일(한국시간 기준)을 입력하면 PAID 상태. 홈페이지 주문 전송이나 실제 결제/환불을 수행하지 않음. 잘못 등록했으면 확정 취소 후 수정. PAID 주문의 변경·취소 처리는 확정 취소 후 기존 변경 검토를 사용. 취소 주문/변경 제안은 매출 및 주문자 통계에서 제외.
- 오늘/이번 달/누적 확정 매출, 최근 7일 일별·12개월 월별 매출, 미확정 주문금액, 주문자별 전체 유효 주문 및 확정 매출 순위. 실제 순이익은 원가·비용 정보가 없어 계산하지 않음. 기존 주문은 소급하여 매출로 확정하지 않음. 매출 정보는 기존 암호화 주문 JSON에 저장, DB 스키마 변경 없음. 집계는 전체 주문에서 계산하고 주문 수/최종 갱신 시각 기준 캐시. 이전 버전의 주문자는 직접 보완 필요.
- 고정 서명: 개인 PC의 JDK keytool로 `keytool -genkeypair -v -keystore flower-release.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias flowerauto` 실행. 키 파일과 암호는 개인 보안 백업에 저장하고 GitHub에 직접 커밋하지 말 것.
- Base64 변환: macOS/Linux `base64 < flower-release.jks | tr -d '\n'` 또는 PowerShell `[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path 'flower-release.jks')))`.
- GitHub Settings > Secrets and variables > Actions > New repository secret에서 FLOWER_KEYSTORE_BASE64(파일 Base64), FLOWER_STORE_PASSWORD, FLOWER_KEY_ALIAS(flowerauto), FLOWER_KEY_PASSWORD 등록. 네 개 모두 입력해야 release 빌드, 전부 없으면 debug만 빌드. 일부 누락 시 실패.
- Actions > FlowerAuto Android > Run workflow 실행. 성공한 FlowerAuto-release 아티팩트의 app-release.apk를 사용. `adb install -r app-release.apk`. 동일 패키지/동일 서명 키/호환 버전이면 기존 데이터 유지. 기존 debug 서명과 release 키가 다르면 업데이트 불가능하므로 최초 전환 전 데이터 손실에 주의(앱 삭제 시 DB 및 Keystore 삭제; 현재 백업 미지원). 이후 키 변경 금지. 로컬 release 빌드는 FLOWER_KEYSTORE_PATH(절대경로), FLOWER_STORE_PASSWORD, FLOWER_KEY_ALIAS, FLOWER_KEY_PASSWORD 환경변수 지정 후 bootstrap 및 flutter build apk --release.
- GitHub Secrets 값은 외부에서 확인/등록하지 않았음. 서명된 APK 생성은 사용자 등록 후 검증 필요.

## 17. v0.4.1 빌드 수정
- Actions #5에서 매출확정 날짜 정규식 삽입 시 소스 일부가 중복되어 Flutter 분석 실패. 중복 제거, 정규식 복원 및 주문/대시보드 기능 유지.

## v0.4.2
- 입력 다이얼로그 종료 애니메이션 완료 이후 컨트롤러 해제, API 설정 검증 및 모델 선택 목록. 기존 모델 ID 유지, GPT-5.4 mini/nano/full 선택 가능. 사용 권한은 연결 테스트로 확인.
- 토스 스타일 참고 블루/뉴트럴 테마, 라이트·다크 카드, 버튼, 탭 및 입력 폼 디자인 개선. Android adaptive 꽃 아이콘 추가.
- 기존 데이터/서명 설정 유지. 다이얼로그 생명주기 회귀 테스트 추가.

## v0.4.3
- 자동 수집은 본문 키워드 필터 통과 시에만 암호화 저장. 공백/문장부호를 무시하고 부분 문자열 검색. 예전 미처리 알림도 분석 전 재검사하며, 기존 저장 데이터를 일괄 삭제하지 않음. 키워드 없는 분할 메시지는 누락될 수 있음. 수동 입력은 무조건 필터 제외.
- 수동 입력은 즉시 주문현황에 분석대기 카드 생성, API 키 및 외부 전송 동의가 있으면 자동 분석 OFF여도 별도로 실행. 결과가 비주문/변경/취소라도 확인필요 카드로 등록. 실패 또는 키/동의 미설정 시 대기 카드 보존. 분석 성공 시 대기 카드를 실제 결과로 교체.
- 주문 삭제 시 확인 후 주문·매출·주문자 통계에서 제거. 원본 수집 기록은 남을 수 있으며 동일 알림 재분석 방지를 위해 상태를 DISCARDED로 지정. 실제 환불 없음.
- 신규 주문 등록 시 Android 앱 알림(개인정보 제외, 배치별 건수), 앱 설정에서 켜고 끌 수 있으며 Android 13+ POST_NOTIFICATIONS 허용 필요.

## v0.4.4 꽃팡 발주 양식
- 사용자 제공 이미지에서 확인되는 41개 상품명 목록(사이트의 전체 상품 목록인지는 미확인), 상품 선택 드롭다운. 원문 상품명이 매칭되지 않으면 상세 상품명으로 보존하고 확인필요 처리.
- 고객 주문금액/원청액/옵션 제외 결제액/옵션 포함 결제액 분리, 수량, 사진 요청, 받는 분/연락처, 배송일/방식/시간/장소, 메시지 종류, 경조사어, 보내는 분 리본글 1~5, 요청사항. 원청액·사이트 결제액은 추정하지 않음. 기본값 수량 1, 리본만, 사진 미요청. 배송 방식은 즉시발송 또는 내부의 시간 지정이며 사이트의 실제 시간 선택 옵션은 미확인.
- DB v3, 기존 암호화 주문 JSON 및 확정 매출 보존. 필수 정보 부족한 미완료 기존 주문은 확인필요로 변경. 꽃팡 열기 버튼은 HTTPS 브라우저 이동만 지원, 복사 버튼으로 수동 입력. 로그인/2차 인증, 사이트 실제 폼 자동입력/발주, 사진 업로드, 옵션 세부 목록 및 결제액 조회는 미연동. 사이트 HTTPS 접근 및 실제 DOM/허용 API 확인 필요. 계정 비밀번호나 OTP는 자동 전송하지 않음.

## v0.4.5 꽃팡 앱 내 브라우저
- HTTPS 꽃팡.net (xn--js0b539d.net) 전용 WebView, 로그인/카카오 인증은 사용자 직접 수행. CookieManager.flush로 정상 세션 쿠키의 영속화를 요청하며 사이트가 세션 쿠키로만 발급하거나 만료/재인증하면 로그인 필요. 사이트의 기기 인증 방식 및 실제 HTTPS 접근은 미검증.
- 본부발주 버튼, 배송지 팝업을 위한 같은 출처 자식 WebView, 닫기/뒤로, 주문별 필드 복사. 자동 발주, 자동 로그인 및 DOM 자동 입력은 미구현. 허용된 HTTPS 출처 외 최상위 이동 및 인증서 오류 차단, 파일 접근/혼합 콘텐츠/네이티브 JS 브리지 없음. 외부 브라우저 대안은 별도 세션. 2차 인증 코드는 수집/입력하지 않음.
- 발주/배송지 검색 화면에서 '폼 구조' 버튼으로 입력 요소의 이름/ID/타입만 복사 가능. 값·쿠키·토큰·본문·hidden/password 필드는 제외. 실제 페이지 DOM 매핑 검증용이며 자동 제출은 없음.
- v0.4.4 테스트 실패 원인인 기존 주문자 라벨 기대값 수정 및 상품 목록 테스트 추가.

## v0.4.6 모바일 발주 양식 자동 입력(실기기 검증 필요)
- 앱 내 본부발주 진입 시 페이지의 실제 DOM 라벨을 검사해 확인 가능한 입력란만 채움. 자동 입력 버튼으로 재시도 및 완료/누락 항목 표시. 기존에 입력된 값 및 readonly/disabled/hidden/password 필드는 덮어쓰지 않음. 초기 select/radio/date 기본값은 명확히 일치할 때만 변경.
- 상세 상품, 수량, 원청액(별도 명시값), 받는 분/연락처, 날짜 및 시간 선택, 상세 장소, 리본 종류/경조사어/리본글, 요청사항 및 현장사진 요청. 실제 모바일 DOM 미확인이라 일부 항목 미매칭 가능. 카드 본문, 결제액, 상품/주소 코드 자동 변경 없음. 상품과 주소 선택 및 최종 발주 직접 진행. 주소 검색 팝업에서 명확한 검색 입력란만 수동 자동입력 버튼으로 검색어 채움(검색 클릭은 하지 않음).
- HTTPS 꽃팡 출처 및 화면 특징 검사, 주문의 지정 필드만 JS에 제공, JS bridge 없음. 로그인/OTP 정보 미전달. 폼 구조 복사 버튼은 화면 유형을 확인하고 입력값 제외. 상단 조작 버튼 노출 개선. 세션/고정 서명/DB 유지.

## v0.4.7 상품 우선 선택 및 모바일 안전 영역
- 모바일 상품표의 실제 41개 꽃 상품 코드 매핑. 코드와 상품명이 모두 유일하게 일치하는 행의 선택을 시도하고, 주문취소(20)/배송비(21)/수거비(52)는 제외. 상품 불명확 시 WebView 임시 근조3단(8), 명확한 축하 문맥이면 축하3단(1); 저장 주문의 상품을 변경하지 않으며 상단에 경고 표시.
- 상품 검색 → 상품 선택 → 발주폼의 상품명 확인 → 배송지 검색어 입력/검색 → 사용자가 결과 선택 → 나머지 입력. 실제 사이트 이벤트/DOM 미확인으로 팝업 자동 열기/행 선택 실패 시 검색 버튼 및 상품 행 직접 선택 필요. 주소 자동 확정 및 자동 발주는 하지 않음. 이미 선택된 상품/주소는 자동 변경하지 않음.
- Android 30+ 시스템바/디스플레이 컷아웃/IME 인셋 반영, 기본 액션바 숨김, 상단 조작바 및 WebView 레이아웃 조정. 실제 갤럭시 화면 확인 필요.

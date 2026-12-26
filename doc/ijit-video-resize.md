# ijit Flutter Web 동영상 편집 연동 안내

## 적용할 리비전

- 구현과 브라우저 테스트를 포함한 로컬 커밋은 `8e529db6336bcd643cf98f5623aee5fb8c21e968`이다. 커밋 제목은 `Preserve and edit responsive Quill video widths on Flutter Web`이다.
- 작업 기준은 `4460858a9ef18c9c19c9fbd7ca1fb0532ba1490c`이다. 이 문서는 구현 커밋을 가리키는 별도 변경이다. 원격 저장소에는 푸시하지 않았다.
- 로컬 검증 시 ijit의 `quill_html_editor` path 의존성이 이 저장소의 해당 리비전을 가리키게 한 뒤 `flutter pub get`을 실행하고 Web 앱을 다시 빌드한다. Git 의존성은 해당 커밋이 원격에 게시된 후 기존 URL의 `ref`에 위 구현 커밋 해시를 지정한다. 잠금 파일의 `resolved-ref`도 확인한다.

## 적용 범위와 호출 방법

`quill_html_editor`의 Flutter Web 에디터에서 동영상을 본문 너비의 100%, 75%, 50%, 25%로 편집할 수 있다. 공개 Dart API와 패키지 버전(2.2.8)은 그대로다. 기존 업로드 버튼과 바이러스 검사 통과 후의 호출도 유지한다.

```dart
await controller.embedVideo(playerUrl);
final html = await controller.getText();
await controller.setText(html);
```

- 작성 화면은 `isEditor: true`, `isEnabled: true`를 사용한다. 초기 HTML은 기존처럼 `text`에 전달할 수 있다.
- `isEditor: false` 또는 `isEnabled: false`이면 재생은 가능하고 편집 메뉴는 표시되지 않는다. 실행 중 `controller.enableEditor(false)`를 호출해도 열린 메뉴와 편집 버튼이 사라진다.
- 업로드, 바이러스 검사, 500 MiB 제한, 글당 1개 제한, 미사용 파일 정리는 계속 ijit과 Django가 담당한다. 에디터의 삭제는 문서에서만 동영상 블록 하나를 제거한다.

## 저장 HTML과 Delta

다음은 로컬 Flutter Web 앱에서 본문 중간에 영상을 삽입하고 50%를 눌렀을 때 `controller.getText()`가 반환한 **실제 한 줄 전체**다. 테스트 서버의 호스트와 포트는 예시 환경에만 해당한다.

```html
<p><strong>before</strong></p><iframe class="ql-video" frameborder="0" allowfullscreen="true" src="http://127.0.0.1:48761/post_video.html#0123456789abcdef0123456789abcdef" width="50%"></iframe><p>after</p>
```

운영 환경에서 사용하는 기본 너비의 예시는 다음과 같다.

```html
<iframe class="ql-video" frameborder="0" allowfullscreen="true" src="https://example.com/post_video.html#0123456789abcdef0123456789abcdef" width="100%"></iframe>
```

- 속성 순서는 계약에 포함하지 않는다. `width`는 문자열 `100%`, `75%`, `50%`, `25%` 중 하나다. 신규 삽입, 속성 누락, 빈 값, 숫자·px 또는 다른 비율은 100%로 처리한다. 기존에 너비가 없던 40% 표시 영상도 100%가 된다.
- Quill Delta의 해당 연산은 `{"insert":{"video":"https://example.com/post_video.html#0123456789abcdef0123456789abcdef"},"attributes":{"width":"50%"}}` 형태다. 저장할 때 CSS로 측정한 픽셀값을 넣지 않는다.
- iframe의 높이는 저장하지 않는다. 에디터 CSS가 본문 기준 백분율, 최대 너비 100%, 16:9, 블록 표시, 기본 왼쪽 정렬을 적용한다. Quill을 거치지 않는 외부 HTML 뷰어에도 동일한 CSS가 필요하다.
- 영상 하나만 있는 문서에서는 Quill이 iframe 뒤에 `<p><br></p>`를 둘 수 있다. 텍스트가 없어도 동영상이 있으면 빈 글로 처리하지 않는다.

## ijit과 Django에서 확인할 사항

1. ijit의 `post_video.html`과 게시글 렌더링 코드가 바깥 `iframe.ql-video`의 `width` 속성이나 인라인 너비를 100%로 덮어쓰지 않도록 한다. 플레이어 페이지 안의 video 요소가 자기 컨테이너를 채우는 100% 설정은 유지해도 된다. 부모 iframe의 너비를 덮어쓰면 표시와 다음 저장 결과가 달라질 수 있다.
2. 저장 전·후 HTML 필터는 iframe의 아래 속성을 보존한다. src의 `#영상ID`도 포함한다. 편집 버튼, 메뉴, 임의 HTML, `srcdoc`, 이벤트 속성, 인라인 style과 height는 동영상 계약에 필요 없다.

| iframe 속성 | ijit에서 허용할 값 |
| --- | --- |
| class | `ql-video` |
| src | 허용한 서비스의 HTTPS 원점과 `/post_video.html#영상ID` 형식. 기존 외부 제공자를 지원하는 경우 승인된 YouTube·Vimeo 임베드 경로도 유지 |
| frameborder | `0` |
| allowfullscreen | `true`로 출력되는 HTML 불리언 속성 |
| width | `100%`, `75%`, `50%`, `25%` 중 하나. 누락·비허용 값은 `100%`로 정규화 |

3. 서버는 URL을 파싱해 허용 원점, 경로, 영상 ID 형식과 접근 권한을 검증한다. 라이브러리의 Web 동영상 처리는 HTTP(S)로 해석되는 URL만 사용하며 서비스별 권한은 판단하지 않는다. 기존 Dart의 YouTube·Vimeo URL 변환은 유지한다.
4. 적용 후 실제 글을 50%로 저장하고 서버 응답의 HTML, 재편집 화면, 조회 화면을 차례로 확인한다. 이번 검증은 ijit의 너비 강제 코드가 없는 로컬 HTML5 플레이어로 진행했다.

## 구현 및 변경 파일

- [lib/src/quill_editor_wrapper.dart](../lib/src/quill_editor_wrapper.dart)에서 기본 Video Blot을 상속해 생성 시 기본값과 허용 너비, URL 처리를 제한했다. 번들 헤더 기준 Quill 2.0.0-dev.3은 이미 width 속성을 Delta로 읽고 쓸 수 있어 별도의 동영상 Clipboard Matcher나 번들 수정이 필요 없었다.
- 영상 우측 상단의 **편집** 버튼이 기존 이미지 패널을 연다. 작은 영상은 컨트롤과 겹치지 않도록 여유 공간이 있으면 버튼과 메뉴를 옆에 둔다. 이미지의 100% 동작(99.7%)과 원래대로 버튼을 유지하고, 영상은 100%·75%·50%·25%·삭제만 표시한다.
- 버튼과 패널은 Quill 본문 밖에 둔다. 영상 내부 DOM을 읽지 않으며 재생 영역을 덮는 레이어도 없다. `formatText`로 기존 iframe의 너비를 변경하고 `deleteText`로 한 블록만 삭제한다. 각 작업 전후로 실행 취소 이력을 구분한다.
- 편집 영역 변경, 로드, 스크롤, 크기 변화를 감지해 프레임 단위로 위치와 높이를 계산한다. 높이가 달라질 때만 `EditorResizeCallback`을 호출한다. 이미지 클릭은 본문에 한 번만 연결하고, 제거된 영상의 버튼과 참조는 정리한다.
- [test/web_video.dart](../test/web_video.dart)는 실제 Flutter Web 위젯과 컨트롤러를 사용하는 브라우저 회귀 테스트다. [doc/ijit-video-resize.md](ijit-video-resize.md)는 이 인계 문서다.

## 검증 결과

Flutter 3.27.1, Dart 3.6.0, Google Chrome 159.0.8154.113(헤드리스)에서 로컬 HTTP 서버와 640×360 MP4를 사용했다. 다음 수치는 920 CSS px 본문에서 측정했다.

| 너비 | iframe 크기(CSS px) | 테스트 글의 에디터 높이(CSS px) |
| --- | --- | --- |
| 100% | 920 × 517.5 | 560 |
| 75% | 690 × 388.125 | 430 |
| 50% | 460 × 258.75 | 301 |
| 25% | 230 × 129.375 | 172 |

- Flutter Web 빌드 및 변경한 두 Dart 파일의 정적 분석을 통과했다.
- 컨트롤러 테스트에서 글 중간 삽입, 네 단계 크기 전환, HTML·Delta 보존, 각 너비의 `setText`와 조회 모드, 초기 `text` 50%, 누락·잘못된 너비, 읽기 전용 전환, 삭제와 커서, 크기·삭제의 실행 취소 및 다시 실행을 확인했다.
- Chrome 입력 테스트에서 삽입 직후 뒤 문단 입력, 재생·일시정지, 19.79초 구간 이동, 볼륨 변경과 음소거, 전체화면 진입·종료를 확인했다. 재생 중 크기를 바꿔도 iframe과 플레이어가 동일했고 재생 시간이 계속 증가했다.
- 340px로 창을 줄였을 때 25% 영상은 85 × 47.8125px이었다. 스크롤, 하단 가장자리 메뉴, 영상 바깥 클릭, 영상만 삭제한 후 최소 높이 100px 복귀를 확인했다.
- 영상 두 개, 이미지, 굵게, 기울임, 링크가 있는 문서에서 선택한 영상만 제거했다. 이미지 크기 조절·원래대로·삭제, 합성 클립보드 이미지 이벤트, 조회 이미지 클릭도 확인했다.

### 재현 방법 및 제약

테스트 진입점은 Flutter Web 앱이다. 임시 Flutter Web 호스트에서 이 저장소를 `quill_html_editor`의 path 의존성으로 지정하고 `test/web_video.dart`를 호스트의 `lib/main.dart`로 복사한다. 호스트의 `web/post_video.html`에 로컬 플레이어를 준비한다. 예를 들어 다음 페이지와 자체 테스트용 `web/sample.mp4`를 사용할 수 있다.

```html
<!doctype html><style>html,body,video{margin:0;width:100%;height:100%;display:block}</style><video controls playsinline src="/sample.mp4"></video>
```

`flutter run -d chrome`으로 실행하면 콘솔과 최상위 HTML의 `data-result`에서 PASS 또는 FAIL을 확인할 수 있다. 주소에 `?manual=1`을 붙여 새로 열면 삽입 직후 상태가 유지된다. 네이티브 재생 컨트롤과 혼합 문서 검증은 자동 회귀 테스트와 별도로 진행했다.

실제 ijit·Django 저장 경로, 외부 YouTube·Vimeo 서버 재생, 모바일 네이티브 WebView는 검증 범위 밖이다. HTML을 다시 주입하거나 삭제를 취소하면 iframe이 새로 만들어질 수 있다. 재생 위치 유지는 같은 iframe의 크기만 바꿀 때 확인했다. 외부 네트워크를 차단한 테스트여서 원격 Roboto 폰트가 로드되지 않았다. 글꼴이나 패딩에 따라 표에 나온 본문 전체 높이는 달라질 수 있다.

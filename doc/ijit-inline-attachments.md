# ijit Flutter Web 본문 첨부파일 연동 명세

## 적용 리비전

- `quill_html_editor` 2.2.8의 최초 첨부파일 구현 커밋은 `90e563d9d6611e716a525db9b6cc08612118cc58`이다. 기준 커밋은 `63c1b35ffb59cf9d0eeafb61a56c98b1fa78aa9a`이다. 인계 문서는 별도 커밋에 포함된다.
- 업로드 진행 표시에는 `uploadingAttachmentId`, 다운로드 진행 표시와 취소에는 `downloadingAttachmentId`와 `onAttachmentCancel`이 포함된 리비전이 필요하다. 로컬에서는 ijit의 path 의존성이 해당 소스를 가리키도록 설정한다. Git 의존성을 쓰는 경우 필요한 인수를 포함한 커밋이 공유 저장소에 올라간 뒤 해당 커밋을 `ref`로 지정하고 `flutter pub get` 후 Web 앱을 다시 빌드한다.
- Flutter Web 전용이다. 신규 외부 의존성이나 툴바 버튼은 없다. 기존 텍스트·이미지·동영상 호출은 그대로 사용한다.

## 작성 화면

이미 업로드와 검사를 마친 파일은 서버가 발급한 ID로 삽입한다. 업로드 전에 카드를 삽입하는 방법은 아래 업로드 예제를 참고한다. 예시의 컨트롤러는 위젯을 소유한 State에서 한 번 만들고 화면을 닫을 때 dispose한다.

```dart
import 'package:quill_html_editor/quill_html_editor.dart';

final controller = QuillEditorController();
List<String> currentIds = [];

QuillHtmlEditor editor(String initialHtml) => QuillHtmlEditor(
  controller: controller,
  isEditor: true,
  isEnabled: true,
  minHeight: 100,
  text: initialHtml,
  onAttachmentsChanged: (ids) {
    currentIds = ids;
  },
);

Future<String> insertUploadedFile() async {
  await controller.insertAttachment(
    attachmentId: 'file_abc123',
    fileName: '컴활 1급 실기 실습자료.xlsx',
    fileSize: 128788,
  );
  currentIds = await controller.getAttachmentIds();
  return controller.getText();
}
```

- 편집기 생성 후 호출한다. 파일 선택 등으로 포커스가 빠지면 마지막 선택 시작점을 사용한다. 명시적으로 `index`를 전달하면 해당 Quill 문서 위치에 삽입한다. 앞뒤 글자와 서식은 유지하고 커서를 첨부 다음에 놓는다. 선택된 텍스트를 덮어쓰지 않는다.
- `attachmentId`는 URL이나 경로가 아닌 비어 있지 않은 식별자다. 공백, 제어 문자, 콜론, 슬래시, 역슬래시, 물음표, #은 받지 않는다. `fileName`에는 경로 없이 원본 이름만 넣는다. 신규 파일은 `fileSize`에 정수 바이트를 전달한다. 0은 `0 B`, null은 크기 표시 생략이다. 1024바이트 단위로 환산하며 128788은 `125.77 KB`로 표시한다.
- 유효하지 않은 인수로 편집기에 삽입하면 `ArgumentError`가 발생한다. 조회·비활성 모드에서는 삽입하지 않는다. 기존 `insertFile(src:, name:, index:)`은 deprecated로 유지하며 `src`를 ID로 해석한다. URL을 ID 대신 전달하던 곳은 신규 API로 전환한다.
- `getAttachmentIds()`와 `onAttachmentsChanged`는 현재 본문의 모든 ID를 **문서 순서대로, 중복을 유지**해 전달한다. 예를 들어 A, B, A 중 B를 지우면 [A, A]가 되고 전체 삭제 시 빈 목록이 된다. 같은 ID 순서로 텍스트만 바뀌거나 커서·정렬이 바뀌면 콜백을 반복하지 않는다. 초기 HTML·`setText`·`setDelta`·붙여넣기·잘라내기·키 삭제·실행 취소 및 다시 실행에서 실제 목록이 달라지면 호출한다.
- 카드를 누르면 선택 표시와 삭제 버튼이 나타난다. Backspace, Delete, 영역 삭제도 같은 길이 1의 Embed를 편집한다. 정렬은 기존 툴바의 문단 정렬을 사용한다. 단독 줄에 놓으려면 빈 문단에 삽입한다.

## 업로드와 바이러스 검사 진행 표시

Flutter Web 작성·수정 화면에서 선택 인수 `String? uploadingAttachmentId`를 사용한다. 기본값은 null이다. 화면의 State에서 현재 업로드 ID를 관리한다.

```dart
String? uploadingId;

QuillHtmlEditor editor(String postBody) => QuillHtmlEditor(
  controller: controller,
  isEditor: true,
  isEnabled: true,
  minHeight: 100,
  text: postBody,
  uploadingAttachmentId: uploadingId,
  onAttachmentsChanged: (ids) {
    currentIds = ids;
  },
);

// 편집기가 준비되면 ijit에서 파일마다 발급한 임시 ID를 전달한다.
// 예시 ID는 @draft_AbCdEf1234567890 이다.
Future<void> uploadFile(String id, Future<void> Function() uploadAndScan) async {
  await controller.insertAttachment(
    attachmentId: id,
    fileName: '실습자료.xlsx',
    fileSize: 128788,
  );
  if (!mounted) return;
  setState(() => uploadingId = id);
  try {
    await uploadAndScan();
  } finally {
    if (mounted && uploadingId == id) {
      setState(() => uploadingId = null);
    }
  }
}
```

- 작성 모드에서는 ID를 그대로 비교한다. `verifiedAttachments`에 없는 임시 ID도 허용한다. 중복 ID 카드 모두에 적용하며, 카드보다 먼저 상태를 전달해도 삽입 시 반영한다.
- 기존 `.attachment-progress`와 CSS 애니메이션, 4px 높이와 색상을 재사용한다. 접근성 이름은 업로드 및 검사로 구분한다. 오른쪽 아이콘은 유지하고 취소 버튼을 만들지 않는다.
- 순차 업로드는 다음 ID로 변경한다. null은 기본 용량 표시를 복원한다. 같은 컨트롤러로 갱신하며 본문 재설정은 필요하지 않다.
- 조회 모드에서는 업로드 ID를 무시한다. 기존 다운로드 진행 표시는 검증된 ID에만 적용한다. 검증되지 않은 카드의 기존 탭 콜백은 유지되므로 실제 다운로드 권한은 ijit이 확인한다.
- 업로드 표시만 바뀌면 HTML·Delta·클립보드·이력·첨부 메타데이터와 본문 변경 콜백에 영향을 주지 않는다. 카드 삭제와 실행 취소는 기존 편집 동작을 사용한다.
- ijit은 파일 선택·검증, 임시 ID 생성, 카드 삽입, 업로드·바이러스 검사, 순차 처리, 성공·실패 알림과 상태 초기화를 담당한다. 저장 시 임시 ID의 서버 ID 변환, 삭제된 카드의 네트워크 처리 정책, 기존 툴바와 에디터 사이 검사 안내 UI 제거도 ijit에서 처리한다.

## 조회 화면

```dart
QuillHtmlEditor viewer({
  required QuillEditorController viewerController,
  required String html,
  required Map<String, AttachmentMetadata> serverFiles,
  required void Function(String id) requestDownload,
  String? downloadingId,
  void Function(String id)? cancelDownload,
}) => QuillHtmlEditor(
  controller: viewerController,
  isEditor: false,
  isEnabled: false,
  minHeight: 100,
  text: html,
  verifiedAttachments: serverFiles,
  onAttachmentTap: requestDownload,
  downloadingAttachmentId: downloadingId,
  onAttachmentCancel: cancelDownload,
);

const serverFiles = {
  'file_abc123': AttachmentMetadata(
    fileName: '컴활 1급 실기 실습자료.xlsx',
    fileSize: 128788,
  ),
};
```

- `isEditor == false` 또는 `isEnabled == false`이면 기본 상태 카드에서 클릭, Enter, Space 입력 하나마다 `onAttachmentTap`이 해당 ID 한 개를 전달한다. 편집이 활성화된 상태에서는 카드를 선택한다.
- 서버에서 확인된 이름·용량을 ID별로 `verifiedAttachments`에 넣는다. 비동기 응답을 받으면 새 Map으로 위젯을 갱신한다. 해당 ID가 있으면 서버 정보를 우선 표시하며 서버의 크기가 null이면 크기를 숨긴다. 이 동작은 표시만 갱신하며 HTML·Delta·실행 취소 이력을 바꾸지 않는다. 정보가 없는 ID는 기존 HTML의 이름·용량을 일반 텍스트로 표시한다.
- 표시 정보나 복사한 ID만으로 다운로드를 허용하지 않는다. ijit이 서버에 해당 글과 파일의 관계 및 사용자 권한을 확인하고 다운로드를 요청한다. 검증 전의 표시도 원하지 않으면 서버 메타데이터를 받은 뒤 조회 위젯을 만든다.

### 다운로드 진행 표시와 취소

두 선택 인수는 Flutter Web의 조회 화면(`isEditor: false`)에만 적용된다. 비활성 작성 화면(`isEditor: true, isEnabled: false`)에서도 업로드 ID는 적용되며 카드의 기존 탭 동작을 유지한다.

1. ijit은 다운로드를 시작할 때 `downloadingAttachmentId`에 해당 ID를 전달한다. 같은 컨트롤러로 위젯을 다시 빌드하면 된다. 본문을 다시 설정할 필요는 없다.
2. `verifiedAttachments`에서 유효한 정보가 확인된 같은 ID의 모든 카드에 진행 막대가 나타난다. 용량을 모르는 파일도 동일하다. 메타데이터가 나중에 도착해도 현재 ID를 기준으로 표시한다. 진행 중인 카드는 탭을 무시하고, 다른 카드는 기존 콜백을 호출한다. 동시에 표시 가능한 ID는 하나이므로 동시 다운로드 허용 여부는 ijit이 결정한다.
3. `onAttachmentCancel`을 전달하면 취소 버튼을 표시한다. 클릭 또는 Enter·Space로 취소를 요청하면 해당 ID만 전달한다. 콜백을 생략하면 진행 막대만 표시한다. 취소 요청 자체로는 상태가 바뀌지 않는다.
4. ijit이 권한 확인, 서명 URL 발급·갱신, 전송과 취소, 오류 표시를 담당한다. 성공·실패·취소 처리가 끝나면 ijit이 `downloadingAttachmentId`를 `null`로 갱신해 원래 카드로 복원한다. 이전 요청의 완료 처리가 새 요청의 상태를 지우지 않도록 확인한다.

진행 막대와 취소 버튼은 일시적인 표시 요소다. HTML·Delta·클립보드와 실행 취소 이력에 저장하지 않는다.

## HTML과 Delta 계약

아래는 Chrome에서 한글 텍스트 사이에 삽입했을 때 `getText()`로 읽는 실제 본문과 대응하는 `getDelta()` 값이다.

```html
<p>앞<span class="ql-attachment" data-attachment-id="file_abc123" data-file-name="컴활 1급 실기 실습자료.xlsx" data-file-size="128788"></span>뒤</p>
```

```json
{
  "ops": [
    {"insert": "앞"},
    {"insert": {"attachment": {"id": "file_abc123", "name": "컴활 1급 실기 실습자료.xlsx", "size": 128788}}},
    {"insert": "뒤\n"}
  ]
}
```

가운데 정렬된 단독 첨부파일의 실제 결과는 다음과 같다. 정렬은 줄바꿈 연산에 저장한다. 우측은 `ql-align-right`와 `right`를 사용하고 기본 좌측은 별도 정렬 속성이 없다.

```html
<p class="ql-align-center"><span class="ql-attachment" data-attachment-id="id1" data-file-name="보고서.xlsx" data-file-size="128788"></span></p>
```

```json
{
  "ops": [
    {"insert": {"attachment": {"id": "id1", "name": "보고서.xlsx", "size": 128788}}},
    {"attributes": {"align": "center"}, "insert": "\n"}
  ]
}
```

용량이 없는 첨부파일은 HTML의 `data-file-size`와 Delta의 `size`를 모두 생략한다. 아래는 Flutter 컨트롤러 테스트에서 직접 기록한 예다.

```html
<p class="ql-align-center"><span class="ql-attachment" data-attachment-id="b" data-file-name="old.pdf"></span></p>
```

- `setText(html)` 또는 초기 `text`로 복원한다. Delta를 사용할 경우 `await controller.setDelta(await controller.getDelta())`처럼 `ops`가 포함된 Map을 전달한다. 글 저장 시에는 두 형식 중 한 형식만 주입하면 된다.
- ijit의 Django 형식 변환기에서 비어 있는 `span.ql-attachment`를 삭제하지 않는다. 본문 내 순서와 문단의 정렬을 보존한다. 파일명은 속성값으로 이스케이프하고 복원할 때 HTML로 실행하지 않는다.
- 저장 HTML에는 ID와 이름, 선택적 크기만 남는다. SVG, 내부 표시 텍스트, 삭제 버튼, 선택 상태, 커서 보호 문자 및 이벤트 속성은 제외된다. 카드만 있는 문서도 빈 문자열로 바꾸지 않는다. 게시글 등록 가능 여부는 ijit 규칙에 따른다.
- 서버에 원본 주소, 서명 URL, 인증 정보, 로컬 경로, 파일 본문을 첨부 메타데이터로 전달하지 않는다. 저장 시에도 각 ID의 유효성과 글에 연결할 권한을 서버에서 확인한다. 에디터의 입력 정규화는 전체 게시글 HTML에 대한 서버 검증을 대체하지 않는다.
- 목록에서 빠진 ID는 실행 취소로 다시 나타날 수 있다. 변경 콜백을 영구 삭제 신호로 사용하지 않는다. 다운로드·업로드 및 GCS 파일 수명 관리는 ijit과 Django가 담당한다.

## 구현 파일과 검증

- [quill_editor_wrapper.dart](../lib/src/quill_editor_wrapper.dart)에 컨트롤러와 위젯 API, HTML 직렬화, 조회 모드 및 기존 미디어 패널 연동을 추가했다.
- [attachment_embed.dart](../lib/src/attachment_embed.dart)에 인라인 Embed, 카드 CSS와 SVG, 클립보드 변환, 선택 및 변경 감지를 구현했다.
- [web_upload.dart](../test/web_upload.dart)는 업로드 상태와 편집 동작을, [web_attachment.dart](../test/web_attachment.dart)는 기존 첨부파일 및 다운로드 동작을 확인한다. [web_video.dart](../test/web_video.dart)와 [web_link.dart](../test/web_link.dart)도 함께 실행했다.

Flutter 3.27.1, Dart 3.6.0, Google Chrome 159.0.8154.113 헤드리스 환경에서 확인했다. 변경한 Dart 파일의 정적 분석, Flutter Web 빌드 및 네 테스트가 통과했다.

| 확인 항목 | 결과 |
| --- | --- |
| 삽입·복원 | 처음·한글 중간·마지막·단독 문단, 포커스 이탈 후 커서, 중복 ID와 문서 순서, HTML·Delta·초기 text 복원 통과 |
| 정렬·서식 | 본문 920px에서 좌·중·우 카드의 왼쪽 좌표가 각각 0·250·500px였다. 굵은 텍스트 사이에 삽입한 카드 양쪽의 서식이 유지됐다. |
| 카드 표시 | 기본 420×74px, 좁은 본문 270×74px. 긴 한글 이름은 말줄임과 확장자 표시, 용량 누락 및 서버 표시값 우선 적용 확인 |
| 편집 | 삭제 버튼, Backspace, Delete, 영역·전체 삭제, 실행 취소·다시 실행, 카드 전후 입력, Chrome 한글 조합 입력 확인 |
| 클립보드·콜백 | 브라우저의 DataTransfer와 합성 cut·paste 이벤트로 위치 이동과 ID 순서 변경 확인. 커서 이동·텍스트 입력·동일 목록 재주입 시 중복 알림 없음 |
| 조회 | 편집 중 탭 콜백 없음. 조회 및 비활성 상태에서만 동작. 클릭·Enter·Space 각각 ID 한 번 전달 |
| 업로드 | 삽입 전 전달된 임시 ID, 중복 카드, 용량 없는 파일, 순차 처리, 메타데이터 갱신, 삭제·실행 취소·다시 실행 확인. 진행 표시 전환 시 본문 변경 콜백이 발생하지 않고 선택 영역과 이력이 유지됨 |
| 업로드 표시 전환 | 420px·270px 너비에서 카드 높이 74px 유지. 긴 본문에서 높이 1305px와 스크롤 위치 280px 유지. Chrome 입력 API로 한글 조합 중 상태 전환과 커서 위치 확인 |
| 다운로드 | 중복 ID 동기화, 검증 정보 갱신, 취소 콜백 추가·제거, 원래 카드 복원 확인. 클릭·Enter·Space로 취소할 때 다운로드 재요청 없음 |
| 다운로드 표시 전환 | 420px·270px 너비에서 카드 높이 74px, 본문 높이 1222px와 스크롤 위치 280px 유지. HTML·Delta·실행 취소 이력 불변, 복사한 HTML을 붙여넣기 변환했을 때 원래 첨부파일 정보만 유지 |
| 입력 정규화 | 이벤트 속성, 삽입된 자식 HTML, 임의의 Delta 필드 제거. 태그 모양 파일명은 문자열로 표시. URL형 ID와 로컬 경로 거부 |
| 미디어·레이아웃 | 이미지 삽입·크기 변경·삭제, 영상 재생 중 크기 변경·전체화면 진입 및 종료·삭제, 링크와 표 삽입 확인. 다섯 문단에서 카드 삭제 후 높이는 158px에서 105px로 복귀 |

재실행하려면 임시 Flutter Web 호스트의 path 의존성으로 이 패키지를 연결하고 테스트 파일을 호스트의 `lib/main.dart`로 복사해 `flutter run -d chrome`으로 실행한다. 콘솔 및 최상위 HTML의 `data-result`에서 PASS 또는 FAIL을 확인할 수 있다. 첨부파일 테스트 주소에 `?manual=1`을 붙이면 빈 편집기에서 시작한다. 기존 동영상 테스트의 로컬 플레이어 구성은 [동영상 인계 문서](ijit-video-resize.md)를 참고한다.

브라우저 키 입력·레이아웃·혼합 미디어 검사는 자동 테스트와 별도로 수행했다. 실제 운영 서버나 OS 파일 선택기는 연결하지 않았다. 한글 조합은 Chrome 입력 API를 사용했고 운영체제별 실제 IME와 시스템 클립보드 연동은 별도 확인 대상이다.

# Samsung Notes for Mac Unofficial

갤럭시에서 필기한 PDF와 삼성노트를 Mac에서 읽는 비공식 앱입니다. 삼성 클라우드에 동기화된 노트를 원래 폴더 구조로 탐색하고, 필요한 문장이나 그림을 선택해 복사할 수 있습니다.

*An unofficial, read-only macOS viewer for Samsung Notes. Browse synced folders, read handwritten PDF annotations, and copy text or images.*

**[v1.5.0 설치 파일 다운로드](https://github.com/ghghghasdf/samsung-notes-for-mac-unofficial/blob/downloads/Samsung-Notes-for-Mac-Unofficial-1.5.0-arm64.dmg?raw=1)** · [SHA-256 확인](https://github.com/ghghghasdf/samsung-notes-for-mac-unofficial/blob/downloads/Samsung-Notes-for-Mac-Unofficial-1.5.0-arm64.dmg.sha256) · [설치 안내](INSTALL.txt)

Apple Silicon(M 시리즈) · macOS 14 이상 · 한국어 인터페이스

## 설치하고 첫 노트 열기

1. DMG 파일을 열고 **Samsung Notes for Mac Unofficial**을 **Applications** 폴더로 드래그합니다.
2. Finder에서 디스크 이미지를 추출하고 **응용 프로그램** 폴더에서 앱을 실행합니다.
3. 갤럭시의 삼성노트에서 삼성 클라우드 동기화를 켭니다. Mac 뷰어 왼쪽 아래에서 **삼성 계정**을 누르고, 함께 제공되는 **Samsung Cloud Notes**에서 같은 계정으로 로그인합니다.
4. 첫 동기화가 끝나면 뷰어로 돌아와 **⌘R**을 누릅니다. 왼쪽에서 폴더를 펼쳐 노트를 선택합니다. 큰 PDF는 처음 열 때 내려받는 데 시간이 걸릴 수 있습니다.

Mac에 저장된 PDF나 지원되는 `.sdocx` 파일만 읽으려면 로그인 과정 없이 **파일 열기…**(⌘O)를 선택하세요.

> 이 앱은 삼성전자와 제휴하지 않은 독립 프로젝트입니다. 배포본은 로컬 서명 빌드이며 Apple 공증을 받지 않았습니다. macOS 보안 설정에 따라 실행이 제한될 수 있습니다.

## 읽기와 복사

- **폴더별** 보기에서는 하위 폴더의 노트까지 합산한 개수를 표시합니다. **최근순** 보기에서는 폴더와 관계없이 마지막으로 수정한 노트부터 보여줍니다.
- 사이드바에서 폴더명, 제목, 본문을 검색할 수 있습니다. 노트를 다시 열면 마지막으로 읽던 페이지로 돌아갑니다.
- PDF 위의 만년필은 필압과 기울기에 따라 굵기가 달라집니다. 형광펜은 손글씨 아래에 일정한 굵기로 표시됩니다.
- 텍스트를 선택할 수 없는 스캔 자료에서는 **글자 인식**을 누르고 원하는 영역을 드래그하세요. macOS의 글자 인식 기능으로 한국어와 영어를 읽어 클립보드에 복사합니다.

| 단축키 | 동작 |
| --- | --- |
| ⌘R | 삼성노트 동기화 |
| ⌘O | 로컬 파일 열기 |
| ⌘F | 현재 PDF에서 검색 |
| ⌘0 | 페이지를 창 너비에 맞추기 |
| ⌘C | 선택한 텍스트 복사 |
| ⇧⌘C | 드래그한 영역을 이미지로 복사 |
| ⇧⌘T | 영역에서 글자를 인식해 복사 |

## 앱 업데이트

앱이 시작될 때와 실행 중 하루에 한 번 GitHub에서 최신 버전을 확인합니다. 새 버전이 있으면 변경 사항을 읽고 **지금 업데이트**, **나중에**, **이 버전 건너뛰기** 중 하나를 선택할 수 있습니다.

- 메뉴 막대에서 **Samsung Notes for Mac Unofficial → 업데이트 확인…**을 선택하면 건너뛴 버전도 다시 확인할 수 있습니다.
- **업데이트 설정…**에서 자동 확인을 끄거나 macOS 알림을 허용할 수 있습니다. 앱을 완전히 종료한 동안에는 실행되지 않으며 다음에 앱을 열면 다시 확인합니다.
- **지금 업데이트**를 누르면 앱이 서명된 배포 정보와 DMG의 SHA-256을 확인하고 설치된 앱을 교체합니다. 새 앱이 실행되지 않으면 이전 버전으로 복원을 시도합니다. 설치 위치에 쓰기 권한이 필요합니다.
- **v1.4.0 또는 그 이전**을 사용 중이면 앱을 종료하고 최신 DMG에서 앱을 한 번 직접 교체하세요. 이후부터 앱 안에서 업데이트할 수 있습니다.

공개 배포본은 GitHub 로그인 없이 업데이트할 수 있습니다. 앱은 업데이트 확인을 위해 GitHub에 접속하며 필기와 삼성 계정 정보는 업데이트 요청에 포함하지 않습니다.

<details>
<summary>비공개 저장소에 접근해야 하는 경우</summary>

GitHub 계정이 해당 저장소를 읽을 수 있어야 합니다. Mac에 연결된 Git 계정이 있으면 앱이 그 연결을 사용합니다. 연결이 없다면 **업데이트 설정…**에서 해당 저장소만 선택한 fine-grained 토큰을 등록할 수 있습니다. 필요한 권한은 Contents 읽기입니다. 앱에 직접 등록한 토큰은 macOS 키체인에 저장되며 같은 화면에서 삭제할 수 있습니다. 이 연결은 삼성 계정과 별개입니다.

</details>

## 데이터와 지원 범위

- 뷰어는 읽기 전용입니다. 갤럭시에서 수정한 내용을 Mac으로 불러오며, Mac에서 원본 노트를 편집하거나 변경 사항을 전송하는 기능은 없습니다.
- 삼성 계정 연결과 동기화는 포함된 Samsung Cloud Notes가 담당합니다. 노트와 첨부 파일은 Mac에 캐시됩니다. 앱을 삭제해도 로그인 정보나 캐시가 남을 수 있습니다. 공유 Mac에서는 사용 후 연결 앱의 로그인 상태와 로컬 데이터를 확인하세요.
- 잠기거나 암호화된 노트는 목록에서 제외합니다. 일부 텍스트 상자와 펜 효과는 원본과 다르게 보일 수 있습니다. 기본 격자 템플릿은 단색 배경으로 표시하고, 삽입 이미지는 문서 끝에 표시할 수 있습니다.
- 노트 목록이 비어 있다면 두 기기의 삼성 계정과 동기화 상태를 확인하세요. PDF 배경이 빠져 있다면 인터넷에 연결한 뒤 해당 노트를 다시 열어 보세요.

## 소스에서 빌드하기

Apple Silicon Mac에서 Xcode Command Line Tools, Swift 6, Rust 1.92 이상을 준비합니다. Git으로 저장소를 복제한 뒤 루트 폴더에서 실행하세요.

```sh
bash Scripts/test.sh
bash Scripts/build.sh
bash Scripts/package.sh
```

첫 빌드에서는 지정된 버전의 Samsung Cloud Notes와 sdocx 소스 및 의존성을 내려받습니다. 앱은 `.build/`에 생성됩니다. 패키징은 Git에 변경 사항을 커밋한 상태에서 실행하며, DMG와 체크섬은 `dist/`에 생성됩니다.

소스와 테스트는 `main` 브랜치에서, 설치 파일은 [`downloads` 브랜치](https://github.com/ghghghasdf/samsung-notes-for-mac-unofficial/tree/downloads)에서 확인할 수 있습니다.

## 업데이트 배포 방식

설치본에는 배포 서명을 확인하는 공개 키가 들어 있습니다. 앱은 `downloads`의 `update.json`에서 서명을 검증한 뒤 새 버전과 변경 사항을 표시합니다. DMG의 크기와 SHA-256도 서명 대상입니다. 소스 코드만 커밋하거나 태그만 추가하면 업데이트 알림이 발생하지 않습니다.

자체 배포판을 만들 때는 원본 프로젝트의 업데이트 주소와 공개 키를 사용하지 마세요. 새 서명 키를 만들고 `Sources/UpdateSource.swift`, `Sources/UpdateTrust.swift`, `Scripts/publish.sh`의 주소와 키를 배포 환경에 맞게 설정하세요. 서명용 개인 키는 저장소와 설치 파일에 포함하지 마세요.

## 오픈소스

[Samsung Cloud Notes](https://github.com/Clascheurduturfu/samsung-cloud-notes)는 계정 연결과 동기화를, [sdocx](https://github.com/twangodev/sdocx)는 로컬 파일 변환을 지원합니다. 펜 렌더링에도 두 프로젝트의 파일 형식 연구를 참고했습니다. 사용한 버전과 라이선스는 [서드파티 고지](Licenses/NOTICES.md)에 정리되어 있습니다.

# Samsung Notes for Mac Unofficial

갤럭시 탭에서 작성한 삼성노트를 Mac에서 읽는 비공식 뷰어입니다. 삼성 클라우드에 동기화된 노트와 손글씨가 있는 PDF를 macOS 앱에서 열 수 있습니다.

[설치용 DMG 다운로드](https://github.com/ghghghasdf/samsung-notes-for-mac-unofficial/blob/downloads/Samsung-Notes-for-Mac-Unofficial-1.4.0-arm64.dmg?raw=1) · [SHA-256 확인](https://github.com/ghghghasdf/samsung-notes-for-mac-unofficial/blob/downloads/Samsung-Notes-for-Mac-Unofficial-1.4.0-arm64.dmg.sha256) · [설치 안내](INSTALL.txt)

**v1.4.0** · Apple Silicon(M 시리즈) · macOS 14 이상 · 한국어

## 설치

1. 이 비공개 저장소에 접근할 수 있는 GitHub 계정으로 로그인하고 DMG를 내려받습니다.
2. 디스크 이미지를 열고 앱을 Applications 폴더로 드래그합니다.
3. 응용 프로그램에서 앱을 실행한 뒤 **삼성 계정**을 눌러 연결 앱에서 로그인합니다.
4. 첫 동기화가 끝나면 뷰어에서 **⌘R**을 누릅니다.

로컬 서명 빌드이며 Apple 공증을 받지 않았습니다. 다른 Mac의 보안 설정에 따라 실행이 제한될 수 있습니다. 개인 계정 정보와 필기는 설치 파일에 포함되지 않습니다. 새 Mac에서는 별도의 로그인이 필요합니다.

## 읽기와 검색

- **폴더별** 보기에서 하위 폴더를 펼칩니다. 폴더 옆 개수에는 하위 폴더의 필기가 포함됩니다. **최근순** 보기는 모든 필기를 수정 시각 순서로 보여줍니다.
- 폴더명, 제목, 본문을 검색하고 마지막으로 보던 필기와 페이지를 다시 엽니다.
- PDF 위에 손글씨와 형광펜을 표시합니다. 만년필은 지점별 필압과 기울기를 반영합니다.
- **파일 열기**에서 PDF와 지원되는 로컬 `.sdocx` 파일을 선택할 수 있습니다.

| 단축키 | 기능 |
| --- | --- |
| ⌘R | 동기화 |
| ⌘O | 로컬 파일 열기 |
| ⌘F | PDF 내 검색 |
| ⌘0 | 폭에 맞추기 |
| ⌘C | 선택한 텍스트 복사 |
| ⇧⌘C | 드래그한 영역을 이미지로 복사 |
| ⇧⌘T | 영역에서 글자를 인식해 복사 |

## 범위와 제한

이 뷰어는 읽기 전용입니다. 로그인과 클라우드 데이터 수신은 별도의 Samsung Cloud Notes 앱을 이용합니다. 노트를 편집하거나 Mac에서 갤럭시로 수정 사항을 전송하는 기능은 제공하지 않습니다.

잠기거나 암호화된 노트는 목록에서 제외합니다. 기본 격자 템플릿은 현재 단색 배경으로 보입니다. 일부 텍스트 상자와 펜 효과는 원본과 다를 수 있고, 삽입 이미지는 문서 끝에 표시될 수 있습니다. 삼성노트에 저장된 마지막 빈 페이지는 유지합니다.

## 소스 빌드

Apple Silicon Mac의 Xcode Command Line Tools, Swift 6과 Rust 1.92 이상이 필요합니다. 최초 빌드는 지정된 버전의 클라우드 연결 앱과 sdocx 소스 및 의존성을 내려받습니다.

```sh
bash Scripts/test.sh
bash Scripts/build.sh
bash Scripts/package.sh
```

빌드된 앱은 `.build/`, 디스크 이미지와 체크섬은 `dist/`에 생성됩니다. 로컬 빌드 결과는 Git에서 제외됩니다. `main`에는 소스와 테스트를 관리하고 `downloads`에는 설치 파일과 체크섬을 보관합니다. 내부 번들 ID는 기존 버전의 마지막 페이지와 폴더 설정을 유지하기 위해 그대로 사용합니다.

이 프로젝트는 삼성전자와 제휴하지 않은 개인 프로젝트입니다. [사용한 오픈소스와 라이선스](Licenses/NOTICES.md)를 참고하세요.

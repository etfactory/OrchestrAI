# OrchestrAI

Mac 안에서만 작동하는 개인 AI 비서입니다. 공개 모델 Gemma 4 12B를 Mac에서 직접 실행하므로 대화와 메일 내용이 외부 서버로 나가지 않습니다.

![OrchestrAI 메인 화면](docs/screenshot.png)

## 할 수 있는 일

- **메일 정리**: Mail 앱의 최근 24시간 받은 메일(최대 20통)을 읽고 중요도, 요약, 할 일을 보여 줍니다. 약속이나 마감이 있으면 일정 후보도 만듭니다. 후보를 열어 확인 버튼을 눌러야 캘린더에 저장됩니다.
- **승인함**: 메일에서 찾은 일정과 할 일을 한곳에 모아 둡니다. 내용을 보고 추가하거나 넘기면 됩니다. 확인할 메일 수는 메뉴 막대 아이콘 옆에 표시됩니다.
- **자동 처리**: 승인함에서 켜면 10분마다 새 메일을 정리합니다. 전원이 연결되어 있고, 2분 넘게 Mac을 쓰지 않고, Mail 앱이 열려 있을 때만 작동합니다. 기본값은 꺼짐입니다.
- **알림**: 승인함에서 켭니다. 자동 처리 중에 찾은 급한 메일을 바로 알리고, 아침 브리핑은 정한 시각이 지나 Mac을 쓰기 시작할 때 확인할 메일과 오늘·내일 일정을 한 번 알려 줍니다. 일정은 OrchestrAI로 다룬 것만 나옵니다. 알림을 누르면 메뉴 막대의 작은 창에서 승인함이 열려 바로 처리할 수 있습니다.
- **일정 추가**: "내일 오후 3시 치과 예약 추가해줘"처럼 말하면 일정 카드를 만듭니다. 확인 버튼을 눌러야 캘린더에 저장됩니다.
- **대화**: 채팅을 프로젝트별로 나눠 관리합니다. 새 채팅에서 부탁한 메일 정리와 일정 추가는 각각 "메일 정리", "일정" 채팅 하나에 모입니다.
- **빠른 호출**: 메뉴 막대 아이콘이나 `⌥Space`로 작은 채팅 창을 엽니다. 아이콘을 오른쪽 클릭하면 메인 창이 열립니다. 처음 실행하면 Mac을 켤 때 자동으로 실행되도록 등록되어 아이콘이 늘 떠 있습니다. 메인 창을 연 상태에서 화면 위 OrchestrAI 메뉴의 "Mac을 켤 때 자동 실행"으로 끌 수 있습니다.

메일을 보내거나 기존 일정을 읽는 기능은 없습니다.

## 필요한 것

- Apple Silicon Mac, macOS 15 이상
- 메모리 24GB 권장 (모델 실행 중 최대 약 9GB 사용)
- 저장 공간 약 7GB (모델)
- Swift 6.2 이상을 포함한 Xcode와 Metal Toolchain

M4 Pro, 메모리 24GB, macOS 27에서만 시험했습니다.

## 설치

Metal Toolchain이 없다면 먼저 설치합니다.

```bash
xcodebuild -downloadComponent MetalToolchain
```

모델을 내려받습니다(약 6.8GB). 인터넷은 이 단계와 첫 빌드에서만 필요합니다.

```bash
scripts/download-model.sh
```

앱을 빌드하고 실행합니다.

```bash
scripts/build-app.sh
```

```bash
open dist/OrchestrAI.app
```

첫 응답은 모델을 불러오느라 10초쯤 걸립니다. 5분 동안 쓰지 않으면 모델을 메모리에서 내립니다.

캘린더와 Mail 권한은 해당 기능을 처음 쓸 때 macOS가 묻습니다. 기본 빌드는 임시 서명을 쓰므로 다시 빌드하면 권한을 또 물을 수 있습니다. 서명 인증서가 있다면 `SIGN_IDENTITY="인증서 이름" scripts/build-app.sh`로 빌드하세요.

## 개인정보와 보안

- **네트워크 차단**: 앱과 메일 도우미 모두 App Sandbox에서 실행되며 네트워크 권한이 없습니다.
- **메일**: 본문은 저장하지 않습니다. 보낸 사람, 제목, 요약, 할 일, 일정 후보는 채팅 기록과 승인함에 남습니다. 처리가 끝난 승인함 기록은 7일이 지나면 지웁니다.
- **캘린더**: 쓰기 전용 권한만 요청하므로 기존 일정을 읽을 수 없습니다.
- **메일 속 지시**: 메일 내용은 요약과 일정 후보를 만드는 데만 씁니다. 사용자가 확인하지 않으면 아무것도 저장하거나 실행하지 않습니다. 메일이 거짓 일정을 제안할 수는 있으니 저장하기 전에 보낸 사람과 내용을 확인하세요.

알아둘 한계도 있습니다.

- 알림에는 메일 제목과 요약이 나옵니다. 잠금 화면에 보이지 않게 하려면 시스템 설정 > 알림에서 미리 보기를 끄세요.
- 채팅 기록은 앱 전용 폴더에 **암호화하지 않은** JSON 파일로 저장됩니다.
- macOS의 Mail 권한은 읽기 전용으로 좁힐 수 없습니다. 읽기만 하는 것은 [고정된 스크립트](Sources/OrchestrAIMailReader/MailScript.swift)로 지킵니다.
- AI의 요약과 날짜 해석은 틀릴 수 있습니다. 중요한 내용은 원문을 확인하세요.

## 구조

| 폴더 | 역할 |
|---|---|
| `Sources/OrchestrAI` | 화면, 캘린더, 단축키 |
| `Sources/OrchestrAIMailReader` | Mail에 접근하는 유일한 도우미 |
| `Sources/OrchestrAICore` | 요청 해석, 메일 요약, 채팅 저장 |
| `Sources/OrchestrAILLM` | Gemma 4 실행 |
| `Sources/OrchestrAIEval` | 예시 문장으로 실제 모델을 시험하는 도구 |

테스트는 모델 없이 실행됩니다.

```bash
swift test --build-system native --scratch-path .build/native
```

## 사용한 것

- 모델: [Gemma 4 12B](https://huggingface.co/google/gemma-4-12B-it) (Apache 2.0)의 [4비트 변환본](https://huggingface.co/mlx-community/gemma-4-12B-it-4bit). 이 저장소에는 들어 있지 않습니다.
- [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) (MIT)
- [swift-transformers](https://github.com/huggingface/swift-transformers) (Apache 2.0)

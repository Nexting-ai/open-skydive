<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">모든 AI 에이전트에 Skydive의 기능을 더하세요.</p>

OpenSkydive는 OpenAI와 제휴 관계가 없는 독립 프로젝트입니다.

OpenSkydive는 평소 사용하는 에이전트에 음성 입력과 Mac 조작 기능을 더하는 오픈 소스 모듈입니다. 어떤 에이전트든 Skydive처럼 자연스럽게 사용하는 것이 목표입니다. 기존 에이전트는 대화 맥락을 유지하고 기본적으로 텍스트를 받습니다. 지원하는 에이전트에는 선택적으로 오디오도 보낼 수 있습니다. 별도의 언어 모델은 필요하지 않습니다.

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="설산 표지를 선택하고 제목을 가운데 정렬한 다음 슬라이드 쇼를 시작합니다.">
</p>

OpenSkydive 0.7.4 · Codex 또는 Claude Code의 로컬 대화를 이어 가거나 MCP로 클라이언트를 연결할 수 있습니다. [Agent / MCP](../../README.md#bring-your-own-agent)

앱은 중국어 간체와 번체를 포함해 8개 언어를 지원합니다. 시스템 설정 → 일반 → 언어 및 지역 → 응용 프로그램에서 언어를 선택하고 OpenSkydive를 다시 여세요.

[아키텍처 및 소스 코드 구조(영어)](../../README.md#architecture) · [Omni 추론 엔진과 오프라인 재생 (영어)](../../research/omni/README.md)

## 소스에서 빌드하기

macOS 14 이상, Swift 6, macOS SDK가 필요합니다. 키보드로 연습할 때는 계정, API 키, 화면 기록 권한이 필요 없습니다.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## 가상 데스크톱에서 연습하기

⌘1로 작업 공간을 열고 **연습**에서 **메모 쓰기**를 선택하세요. 입력 중에 **할 일 클릭**을 누르면 작성한 내용은 그대로 남고 가상 할 일이 완료됩니다.

## 주 디스플레이에서 버튼 찾기

프로젝트 폴더에서 터미널을 하나 더 열고 `Support/test-window`를 실행하세요. **Activate** 버튼이 보이도록 창을 배치하세요.

1. **실시간 → 로컬 명령**에서 **화면 읽기 허용 · 미리 보기만**을 누르세요. `指向 Activate`를 입력하면 일치하는 버튼이 하나일 때 그 위치에 원이 표시됩니다.
2. 실제 클릭을 시험하려면 **중지**를 누르고 테스트 창으로 전환했다가 돌아오세요. **이 세션에서 실제 클릭과 입력 허용**를 켜고 세션을 시작한 뒤 대상 앱을 확인하세요.
3. `点击 Activate`를 입력하고 위치를 확인한 뒤 **이 단계 승인**를 누르세요. **已点击**가 표시되면 `输入 Sky42`를 입력하고 다시 승인하세요. 터미널에 `matched`가 표시됩니다.

한 세션은 최대 2분 또는 6회 동작까지입니다. **중지**를 누르거나 앱에 포커스가 있을 때 Esc를 누르면 중지됩니다. 이미 전달된 입력이나 전송된 요청은 취소할 수 없습니다.

## 권한과 개인정보

미리 보기에는 화면 기록 권한이 필요하고 실제 조작에는 손쉬운 사용 권한도 필요합니다. 음성 입력은 마이크 및 음성 인식 권한과 현재 시스템 언어의 기기 내 음성 인식 지원이 필요합니다. 실시간 모드의 로컬 명령은 중국어 동사를 사용하며 중국어 간체와 영어로 된 화면 문구를 인식합니다.

로컬 명령은 오프라인으로 사용할 수 있습니다. 이미지 인식 모델을 쓰려면 **실시간 → 스트리밍 비전**에 Chat Completions 전체 URL과 모델 이름을 입력하고 필요하면 토큰을 추가하세요. **이 이미지만 전송**을 누르기 전에 주 디스플레이 전체 캡처와 전송 주소를 확인하세요. 서비스에 이미지, 지시 사항, 입력한 텍스트가 포함될 수 있는 작업 기록이 전송됩니다. 이미지 전송과 동작 실행은 매번 따로 승인합니다.

## 파란 칸 클릭 반응 시간

OpenAI는 모델로 파란 칸을 찾고, Mac에서는 색상만 감지합니다. 두 방식의 시간을 직접 비교할 수 없으며 어느 쪽도 OpenSkydive 자체의 성능을 측정하지 않습니다.

<p align="center">
  <picture>
    <source type="image/avif" srcset="../blue-grid/blue-traces.avif">
    <img src="../blue-grid/trace-preview.webp" width="840" alt="파란 칸의 위치를 보여 주는 여섯 가지 테스트. 위는 OpenAI, 아래는 Mac에서 실행한 결과입니다.">
  </picture>
  <br><sub>빛의 궤적은 OpenAI 영상과 Mac 로그에 나온 파란 칸의 위치를 순서대로 연결한 것입니다. 마우스 경로를 나타내지는 않습니다.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/blue-grid/blue-traces.mp4">MP4 · 60 fps</a> · <a href="https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538">원본 영상</a>
</p>

| 출처 | 테스트 대상 | 평균 반응 시간 |
| --- | --- | ---: |
| OpenAI 공식 | ChatGPT Computer Use | 4,656 ms |
| OpenAI 공식 | Skydive Default | 276 ms |
| OpenAI 공식 | Skydive Fastest | 178 ms |
| 로컬 측정 | Nexting MCP | 203.20 ms |
| 로컬 측정 | Cua Driver | 117.91 ms |
| 로컬 측정 | Nexting Realtime | 26.43 ms |

OpenAI 수치는 공식 영상 마지막에 나오는 60초 평균으로 모델의 판단 시간을 포함합니다. 로컬 테스트는 같은 Mac에서 16 × 16 격자에 같은 순서로 목표를 표시했습니다. 연습 3회 후 그리기 명령을 보낸 시점부터 테스트 창이 올바른 클릭을 받을 때까지의 시간을 평균했습니다.

Nexting MCP는 수동 입력을 감지해 26.47초에 멈췄으며 130회 성공했습니다. Cua Driver와 Nexting Realtime은 각 60초 동안 각각 507회와 2,237회 성공했습니다. [측정 방법 및 데이터](https://nexting-ai.github.io/open-skydive/blue-grid/)

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [데모 방식](../voice-demo.md)<br>
<sub>합성 음성 명령 한 번으로 로컬 규칙 기반 클라이언트가 Mac 테스트 앱에서 세 번 클릭합니다.</sub>

## 컴퓨터에서 자리를 비울 때

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_ko)을 사용하면 컴퓨터에서 실행 중인 Codex나 Claude Code를 휴대폰에서 관리할 수 있습니다. 별도 제품이므로 OpenSkydive 세션은 이어서 사용할 수 없습니다.

[모델 연결 규격(영문)](../GUIDE.md#connect-a-vision-model) · [개발 및 테스트(영문)](../ARCHITECTURE.md#development) · [MIT 라이선스](../../LICENSE)

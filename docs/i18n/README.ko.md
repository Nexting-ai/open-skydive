<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">모든 AI 에이전트에 Skydive의 기능을 더하세요.</p>

OpenSkydive는 OpenAI와 제휴 관계가 없는 독립 프로젝트입니다.

OpenSkydive는 OpenAI Skydive를 대체할 수 있는 오픈 소스 Mac 앱입니다. 로컬 명령을 사용하거나 원하는 비전 모델을 연결하세요. 클릭하기 전에 위치를 확인하고 입력 도중에 지시를 바꿀 수 있습니다.

<p align="center">
  <img src="../practice-demo.gif" width="40%" alt="가상 데스크톱에서 메모 입력을 중단하고 집중 모드 스위치를 켜는 모습">
  &nbsp;
  <img src="../live.png" width="40%" alt="로컬 명령을 미리 보는 실시간 협업 화면.">
  <br><em>왼쪽은 입력 도중 작업을 바꾸는 연습 화면이고 오른쪽은 실시간 협업 화면입니다.</em>
</p>

0.2.0 버전은 외부 에이전트가 데스크톱을 직접 조작할 수 있는 MCP 서버나 CLI를 아직 제공하지 않습니다. [연동 진행 상황 보기(영어)](../../README.md#bring-your-own-agent)

Swift와 SwiftUI로 만든 프로토타입입니다. 앱 화면은 중국어 간체로 표시되므로 아래 설명에 실제 버튼 이름을 함께 적었습니다.

[아키텍처 및 소스 코드 구조(영어)](../../README.md#architecture)

## 소스에서 빌드하기

macOS 14 이상, Swift 6, macOS SDK가 필요합니다. 키보드로 연습할 때는 계정, API 키, 화면 기록 권한이 필요 없습니다.

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## 가상 데스크톱에서 연습하기

첫 탭인 **实时演练**에서 `point to todo`를 입력하고 Return 키를 누르세요. 파란 포인터가 할 일로 이동합니다. `click todo`를 입력하면 완료로 표시됩니다.

**写长便签**(긴 메모 쓰기)을 누르고 글자가 나타나는 동안 **点击专注**(집중 모드 클릭)를 누르세요. 입력한 내용은 그대로 남고 가상 스위치가 켜집니다. Mac의 실제 집중 모드 설정은 그대로입니다. **重置**를 누르면 처음으로 돌아갑니다.

## 주 디스플레이에서 버튼 찾기

프로젝트 폴더에서 터미널을 하나 더 열고 `Support/test-window`를 실행하세요. **Activate** 버튼이 보이도록 창을 배치하세요.

1. **实时协作 → 本机口令**에서 **同意读取主屏 · 仅预览**(미리 보기 전용)을 누르세요. `指向 Activate`를 입력하면 일치하는 버튼이 하나일 때 그 위치에 원이 표시됩니다.
2. 실제 클릭을 시험하려면 **停止**를 누르고 테스트 창으로 전환했다가 돌아오세요. **本次允许真实点击和打字**를 켜고 세션을 시작한 뒤 대상 앱을 확인하세요.
3. `点击 Activate`를 입력하고 위치를 확인한 뒤 **确认执行这一步**(이번 동작 승인)를 누르세요. **已点击**가 표시되면 `输入 Sky42`를 입력하고 다시 승인하세요. 터미널에 `matched`가 표시됩니다.

한 세션은 최대 2분 또는 6회 동작까지입니다. **停止**를 누르거나 앱에 포커스가 있을 때 Esc를 누르면 중지됩니다. 이미 전달된 입력이나 전송된 요청은 취소할 수 없습니다.

## 권한과 개인정보

미리 보기에는 화면 기록 권한이 필요하고 실제 조작에는 손쉬운 사용 권한도 필요합니다. 음성 입력은 마이크 및 음성 인식 권한과 현재 시스템 언어의 기기 내 음성 인식 지원이 필요합니다. 실시간 모드의 로컬 명령은 중국어 동사를 사용하며 중국어 간체와 영어로 된 화면 문구를 인식합니다.

로컬 명령은 오프라인으로 사용할 수 있습니다. 이미지 인식 모델을 쓰려면 **实时协作 → 流式视觉模型**에 Chat Completions 전체 URL과 모델 이름을 입력하고 필요하면 토큰을 추가하세요. **同意发送这一张**을 누르기 전에 주 디스플레이 전체 캡처와 전송 주소를 확인하세요. 서비스에 이미지, 지시 사항, 입력한 텍스트가 포함될 수 있는 작업 기록이 전송됩니다. 이미지 전송과 동작 실행은 매번 따로 승인합니다.

## 파란 칸 클릭 반응 시간

파란 칸을 클릭하면 다음 칸이 나타납니다. 왼쪽은 모델이 위치를 판단하고 오른쪽은 색상만 감지합니다. 두 그룹의 시간을 직접 비교할 수 없으며 OpenSkydive 자체를 측정한 결과도 아닙니다.

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

| 출처 | 테스트 대상 | 평균 반응 시간 |
| --- | --- | ---: |
| OpenAI 공식 | ChatGPT Computer Use | 4,656 ms |
| OpenAI 공식 | Skydive Default | 276 ms |
| OpenAI 공식 | Skydive Fastest | 178 ms |
| 로컬 측정 | Nexting MCP | 203.20 ms |
| 로컬 측정 | Cua Driver | 117.91 ms |
| 로컬 측정 | Nexting Realtime | 26.43 ms |

OpenAI 수치는 공식 영상 마지막에 나오는 60초 평균으로 모델의 판단 시간을 포함합니다. 로컬 테스트는 같은 Mac에서 16 × 16 격자에 같은 순서로 목표를 표시했습니다. 연습 3회 후 그리기 명령을 보낸 시점부터 테스트 창이 올바른 클릭을 받을 때까지의 시간을 평균했습니다.

Nexting MCP는 수동 입력을 감지해 26.47초에 멈췄으며 130회 성공했습니다. Cua Driver와 Nexting Realtime은 각 60초 동안 각각 507회와 2,237회 성공했습니다. [측정 방법 및 데이터](https://ericshang98.github.io/open-skydive/blue-grid/)

## 컴퓨터에서 자리를 비울 때

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_ko)을 사용하면 컴퓨터에서 실행 중인 Codex나 Claude Code를 휴대폰에서 관리할 수 있습니다. 별도 제품이므로 OpenSkydive 세션은 이어서 사용할 수 없습니다.

[모델 연결 규격(영문)](../GUIDE.md#connect-a-vision-model) · [개발 및 테스트(영문)](../ARCHITECTURE.md#development) · [MIT 라이선스](../../LICENSE)

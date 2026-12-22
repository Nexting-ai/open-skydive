<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">평소 쓰는 에이전트에게 말로 Mac 조작을 맡기세요</h2>

ChatGPT의 [Skydive](https://openai.com/index/meet-skydive/)는 모델이 음성과 데스크톱 영상을 실시간으로 받아 [작업 중에도 지시를 바꿀 수 있습니다](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows). OpenSkydive는 기존 대화에 음성 입력과 Mac 제어 도구를 더하는 독립 오픈 소스 프로젝트입니다. 기본 설정에서 Codex와 Claude Code는 Mac에서 변환한 음성 텍스트와 화면 캡처 이미지를 받습니다.

[Mac 설정](#mac) · [TypeScript](../../Runtime/README.md) · [직접 만든 에이전트 연결](../integrate.md) · [Omni 오프라인 재생](../../research/omni/README.md) · [Linux + H200](../../research/omni/DEPLOY.md) · [Skydive 벤치마크](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="설산 표지를 선택하고 제목을 가운데 정렬한 다음 슬라이드 쇼를 시작합니다.">
</p>

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [데모 방식](../voice-demo.md)<br>
<sub>합성 음성 명령 한 번으로 로컬 규칙 기반 클라이언트가 Mac 테스트 앱에서 세 번 클릭합니다.</sub>

## Mac

macOS 14 이상, Swift 6, macOS SDK가 필요합니다. 키보드로 연습할 때는 계정, API 키, 화면 기록 권한이 필요 없습니다.

```bash
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

⌘1로 작업 공간을 열고 **연습**에서 **메모 쓰기**를 선택하세요. 입력 중에 **할 일 클릭**을 누르면 작성한 내용은 그대로 남고 가상 할 일이 완료됩니다.

**빠른 작업**은 기본으로 켜져 있습니다. 데스크톱 접근을 허용한 경우 화면 조작을 지시하면 주 화면 전체와 화면에 보이는 컨트롤 정보가 모델 제공업체로 즉시 전송될 수 있습니다. 마이크를 켜기 전에 **음성**에서 설정을 변경하세요. **권한 취소**를 누르면 화면 공유를 끄고 대화를 이어갈 수 있습니다.

플로팅 바에서 에이전트 이름을 클릭하고 Codex 또는 Claude Code에서 [진행 중인 작업이 없는 대화](../session-link.md#in-the-floating-bar)를 선택하세요. 마이크를 켜고 요청을 말하세요. macOS에서 메시지가 표시되면 화면 기록과 손쉬운 사용을 허용하세요. 마이크를 다시 클릭하면 세션이 종료됩니다. 이미 실행한 작업은 그대로 남습니다.

## 직접 만든 에이전트 연결

기존 세션에 [실험용 TypeScript 모듈](../../Runtime/README.md)을 직접 추가하세요. 음성 인식 중간 결과와 공유가 허용된 화면을 전달하면 말하는 동안 모델이 조작 계획을 수정할 수 있습니다. 최종 텍스트를 받은 에이전트는 권한과 포커스, 대상을 다시 확인한 후 조작하고 결과를 기록해야 합니다.

저장소 루트에서 Node.js 22.18 이상으로 오프라인 예제를 실행해 보세요. 파란색 선택을 취소하고 녹색 가상 버튼만 클릭합니다.

```sh
node --experimental-strip-types Runtime/example.ts
```

Mac 앱을 사용하는 경우 [MCP](../integrate.md)로 데스크톱 제어 도구를 연결하세요. 실시간 오디오를 받으려면 클라이언트에 [ACP 확장 기능](../live-agent.md)을 구현해야 합니다. JPEG 미리보기 공유에는 별도 권한이 필요합니다. 입력을 연속으로 처리할 수 있는지는 추론 엔진에 따라 달라집니다.

[아키텍처](../../README.md#architecture) · [Agent / MCP](../../README.md#bring-your-own-agent)

## Omni 오프라인 재생

Omni는 Mac 앱과 별도로 실행하는 실험용 프로토타입입니다. 저장소 루트에서 다음 명령을 실행하면 가상 키패드로 지시를 바꾼 기록을 재생할 수 있습니다. Python 3.11 이상이면 GPU나 모델 가중치 없이 실행됩니다.

```sh
cd research/omni
python3 -m openskydive_omni demo
```

모델은 6에서 7로 선택을 바꿨지만 “멈춰”라는 지시 후에 7을 한 번 더 눌렀습니다. 별도로 재생했을 때는 로컬 중지 기능이 두 번째 입력을 차단했습니다. [Qwen2.5-Omni에 직접 녹음한 음성을 입력](../../research/omni/DEPLOY.md)하려면 Linux와 H200을 사용하세요.

## Skydive 벤치마크

[OpenAI](https://openai.com/index/meet-skydive/)는 화면에 새 정보가 나타난 순간부터 올바른 클릭까지 걸린 시간을 측정합니다. Omni는 발화가 끝난 순간부터 가상 키 입력까지 측정하므로 두 수치를 직접 비교할 수 없습니다. [측정 방식과 한계](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

## 컴퓨터에서 자리를 비울 때

[Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_ko)을 사용하면 컴퓨터에서 실행 중인 Codex나 Claude Code를 휴대폰에서 관리할 수 있습니다. 별도 제품이므로 OpenSkydive 세션은 이어서 사용할 수 없습니다.

[모델 연결 규격(영문)](../GUIDE.md#connect-a-vision-model) · [개발 및 테스트(영문)](../ARCHITECTURE.md#development) · [MIT 라이선스](../../LICENSE)

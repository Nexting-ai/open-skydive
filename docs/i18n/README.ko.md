<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <strong>한국어</strong> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

## 말을 듣고 화면을 보면서 누를 키를 바꿀 수 있을까요?

OpenSkydive의 Omni 실험에서는 **Qwen2.5-Omni-7B**를 다시 학습하지 않고 같은 가중치로 추론 시점을 바꿨습니다. 모델은 음성이 들어오는 동안 바뀌는 화면을 보고 누를 키의 후보를 수정합니다. 실제 키 입력은 발화가 끝났다고 확인한 뒤에만 실행합니다.

[추론 코드와 Python API](../../research/omni/README.md) · [Linux와 H200에 배포](../../research/omni/DEPLOY.md) · [실험 기록과 검증 방법](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive) · [직접 만든 에이전트 연결](../integrate.md) · [Mac 설정](#mac)

H200 한 장에서 중국어 합성 음성으로 만든 네 개의 지시를 800밀리초 간격으로 재생했습니다. 같은 음성과 화면으로 세 번 반복해 두 번째부터 네 번째까지 총 아홉 번을 측정했습니다. 발화가 끝난 것으로 표시된 시점부터 가상 숫자 키패드에서 올바른 키를 누르기까지 170밀리초 이내에 성공한 횟수는 발화 종료 후 전체 음성을 전달했을 때 **3/9**, 스트리밍 추론에서 **9/9**였습니다.

별도 실험에서 스트리밍 모델은 도중에 바꾼 지시를 **3/3** 따랐지만, 단독으로 말한 “정지” 명령은 **0/3**에 그쳤습니다. 매번 키를 한 번 더 눌렀습니다. 실제 데스크톱 성능을 측정하거나 공식 [Skydive](https://openai.com/index/meet-skydive/)와 같은 조건에서 비교하지 않았습니다.

## 기록에서 결과 다시 계산하기

Python 3.11 이상에서 저장된 이벤트를 다시 채점할 수 있습니다. 새로 추론하지 않으므로 GPU나 모델 가중치가 필요 없습니다.

```sh
git clone --depth 1 --branch v0.2.1 https://github.com/Nexting-ai/open-skydive-bench.git
cd open-skydive-bench
python3 -B Skydive/report.py
```

## 직접 만든 에이전트 연결

기존 세션에 [실험용 TypeScript 모듈](../../Runtime/README.md)을 직접 추가하세요. 음성 인식 중간 결과와 공유가 허용된 화면을 전달하면 말하는 동안 모델이 조작 계획을 수정할 수 있습니다. 최종 텍스트를 받은 에이전트는 권한과 포커스, 대상을 다시 확인한 후 조작하고 결과를 기록해야 합니다.

Mac 앱을 사용하는 경우 [MCP](../integrate.md)로 데스크톱 제어 도구를 연결하세요. 실시간 오디오를 받으려면 클라이언트에 [ACP 확장 기능](../live-agent.md)을 구현해야 합니다. JPEG 미리보기 공유에는 별도 권한이 필요합니다. 입력을 연속으로 처리할 수 있는지는 추론 엔진에 따라 달라집니다.

## Mac

Mac 앱은 Omni 실험과 별도로 동작합니다. 기본 설정에서 Codex와 Claude Code는 로컬 음성 인식 결과와 도구가 반환한 화면 이미지를 받습니다. macOS 14 이상, Swift 6, macOS SDK가 필요합니다.

```bash
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

**빠른 작업**은 기본으로 켜져 있습니다. 데스크톱 접근을 허용한 경우 화면 조작을 지시하면 주 화면 전체와 화면에 보이는 컨트롤 정보가 모델 제공업체로 즉시 전송될 수 있습니다. 마이크를 켜기 전에 **음성**에서 설정을 변경하세요. **권한 취소**를 누르면 화면 공유를 끄고 대화를 이어갈 수 있습니다.

플로팅 바에서 에이전트 이름을 클릭하고 Codex 또는 Claude Code에서 [진행 중인 작업이 없는 대화](../session-link.md#in-the-floating-bar)를 선택하세요. 마이크를 켜고 요청을 말하세요. macOS에서 메시지가 표시되면 화면 기록과 손쉬운 사용을 허용하세요. 마이크를 다시 클릭하면 세션이 종료됩니다. 이미 실행한 작업은 그대로 남습니다.

[모델 연결 규격(영문)](../GUIDE.md#connect-a-vision-model) · [개발 및 테스트(영문)](../ARCHITECTURE.md#development) · [MIT 라이선스](../../LICENSE)

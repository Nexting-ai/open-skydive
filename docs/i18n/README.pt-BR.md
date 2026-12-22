<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <strong>Português (Brasil)</strong>
</p>

<h2 align="center">Controle o Mac por voz com o agente que você já usa.</h2>

No [Skydive](https://openai.com/index/meet-skydive/), o modelo do ChatGPT recebe áudio e vídeo da tela em tempo real. Você pode [mudar de ideia durante a tarefa](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows). O OpenSkydive é um projeto independente de código aberto que adiciona voz e controle do Mac às suas conversas. Por padrão, o Codex e o Claude Code recebem a transcrição local e capturas de tela individuais.

[Configurar o Mac](#mac) · [TypeScript](../../Runtime/README.md) · [Conectar seu agente](../integrate.md) · [Testar o Omni offline](../../research/omni/README.md) · [Linux + H200](../../research/omni/DEPLOY.md) · [Testes do Skydive](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="Escolher as montanhas, centralizar o título e iniciar a apresentação.">
</p>

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [Como funciona](../voice-demo.md)<br>
<sub>Um comando de voz, três cliques em um app de teste para Mac. Voz sintética e cliente local baseado em regras.</sub>

## Mac

Você precisa do macOS 14 ou posterior, do Swift 6 e do SDK do macOS. Para praticar com o teclado, não é preciso ter conta, chave de API ou permissão para gravar a tela.

```bash
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

Abra o espaço de trabalho com ⌘1. Em **Prática**, selecione **Escrever nota** e, durante a digitação, **Clicar na tarefa**. A nota parcial fica visível e a tarefa virtual é marcada.

As **Ações rápidas** vêm ativadas. Com acesso à área de trabalho, um comando visual pode enviar de imediato a tela principal inteira e os controles visíveis ao provedor do modelo. Altere essa opção em **Voz** antes de ligar o microfone. Clique em **Revogar** para continuar falando sem compartilhar a tela.

Clique no nome do agente na barra flutuante e escolha uma [conversa sem tarefas em andamento](../session-link.md#in-the-floating-bar) do Codex ou do Claude Code. Ligue o microfone e diga o que deseja fazer. Se o macOS solicitar, permita a gravação de tela e o acesso aos recursos de acessibilidade. Clique no microfone novamente para encerrar. As ações já executadas permanecem.

## Conectar seu agente

Incorpore o [módulo experimental em TypeScript](../../Runtime/README.md) à sua sessão. Envie transcrições parciais e capturas autorizadas para o modelo revisar o plano enquanto você fala. Ao receber o texto final, o agente deve conferir de novo as permissões, o foco e o alvo antes de agir e registrar o resultado.

Na raiz do projeto, execute o exemplo offline com o Node.js 22.18 ou superior. Ele descarta o azul e clica apenas no botão verde virtual.

```sh
node --experimental-strip-types Runtime/example.ts
```

No app para Mac, integre as ferramentas de controle do Mac via [MCP](../integrate.md). Para receber áudio ao vivo, implemente a [extensão do ACP](../live-agent.md). As prévias em JPEG exigem uma autorização separada. O processamento contínuo depende do seu mecanismo de inferência.

[Arquitetura](../../README.md#architecture) · [Agent / MCP](../../README.md#bring-your-own-agent)

## Testar o Omni offline

O Omni é um protótipo que funciona separadamente do app para Mac. Na raiz do projeto, use o Python 3.11 ou superior para reproduzir uma correção gravada em um teclado virtual. A reprodução dispensa GPU e pesos do modelo.

```sh
cd research/omni
python3 -m openskydive_omni demo
```

O modelo mudou do 6 para o 7, mas pressionou o 7 novamente após ouvir “pare”. Em outra reprodução, o mecanismo de parada local bloqueou o segundo toque. Para [testar o Qwen2.5-Omni com dados próprios](../../research/omni/DEPLOY.md), use Linux com uma GPU H200.

## Testes do Skydive

A [OpenAI](https://openai.com/index/meet-skydive/) mede o tempo entre o aparecimento de uma nova informação na tela e o clique correto. O Omni mede do fim da fala até o toque em uma tecla virtual. Os tempos não são diretamente comparáveis. [Método e limites dos testes](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive).

## Quando estiver longe do Mac

[Controle o Codex ou o Claude Code pelo celular com o Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_pt_br). É um produto independente e não permite retomar sessões do OpenSkydive.

[Conexão de modelos em inglês](../GUIDE.md#connect-a-vision-model) · [Desenvolvimento e testes em inglês](../ARCHITECTURE.md#development) · [Licença MIT](../../LICENSE)

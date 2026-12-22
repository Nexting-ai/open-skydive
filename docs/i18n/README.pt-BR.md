<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <strong>Português (Brasil)</strong>
</p>

## O modelo consegue mudar de ideia enquanto você fala?

No experimento Omni do OpenSkydive, alteramos o momento em que o **Qwen2.5-Omni-7B** faz as previsões. Mantivemos os mesmos pesos, sem treinar o modelo novamente. À medida que recebe trechos de áudio e vê as mudanças na tela, o modelo revê qual tecla deve pressionar. A tecla só é acionada após a confirmação do fim da fala.

[Código de inferência e API Python](../../research/omni/README.md) · [Implantação no Linux com H200](../../research/omni/DEPLOY.md) · [Dados e método](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive) · [Conectar seu agente](../integrate.md) · [Configurar o Mac](#mac)

Em uma única GPU H200, repetimos três vezes a mesma sequência de quatro comandos em mandarim com voz sintética e intervalos de 800 ms. Nos comandos 2 a 4, medimos o tempo entre o fim da fala marcado na gravação e o acionamento da tecla correta em um teclado numérico virtual. Com as mesmas imagens, **3/9** ações ficaram dentro da meta de 170 ms com o áudio completo enviado ao fim da fala e **9/9** com o áudio em fluxo contínuo.

Em um teste separado, o modelo em fluxo contínuo seguiu **3/3** correções. A taxa de sucesso foi de **0/3** para o comando de parada dito separadamente. O modelo pressionou uma tecla a mais a cada vez. Não testamos em uma área de trabalho real nem fizemos uma comparação direta com o [Skydive](https://openai.com/index/meet-skydive/).

## Recalcular os resultados offline

Com Python 3.11 ou superior, você pode recalcular as pontuações a partir dos eventos registrados. O comando não executa uma nova inferência e dispensa GPU e pesos do modelo.

```sh
git clone --depth 1 --branch v0.2.1 https://github.com/Nexting-ai/open-skydive-bench.git
cd open-skydive-bench
python3 -B Skydive/report.py
```

## Conectar seu agente

Incorpore o [módulo experimental em TypeScript](../../Runtime/README.md) à sua sessão. Envie transcrições parciais e capturas autorizadas para o modelo revisar o plano enquanto você fala. Ao receber o texto final, o agente deve conferir de novo as permissões, o foco e o alvo antes de agir e registrar o resultado.

No app para Mac, integre as ferramentas de controle do Mac via [MCP](../integrate.md). Para receber áudio ao vivo, implemente a [extensão do ACP](../live-agent.md). As prévias em JPEG exigem uma autorização separada. O processamento contínuo depende do seu mecanismo de inferência.

## Mac

O app para Mac funciona de forma independente do experimento Omni. Por padrão, o Codex e o Claude Code recebem transcrições locais e capturas de tela fornecidas pelas ferramentas. Você precisa do macOS 14 ou posterior, do Swift 6 e do SDK do macOS.

```bash
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

As **Ações rápidas** vêm ativadas. Com acesso à área de trabalho, um comando visual pode enviar de imediato a tela principal inteira e os controles visíveis ao provedor do modelo. Altere essa opção em **Voz** antes de ligar o microfone. Clique em **Revogar** para continuar falando sem compartilhar a tela.

Clique no nome do agente na barra flutuante e escolha uma [conversa sem tarefas em andamento](../session-link.md#in-the-floating-bar) do Codex ou do Claude Code. Ligue o microfone e diga o que deseja fazer. Se o macOS solicitar, permita a gravação de tela e o acesso aos recursos de acessibilidade. Clique no microfone novamente para encerrar. As ações já executadas permanecem.

[Conexão de modelos em inglês](../GUIDE.md#connect-a-vision-model) · [Desenvolvimento e testes em inglês](../ARCHITECTURE.md#development) · [Licença MIT](../../LICENSE)

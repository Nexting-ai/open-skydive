<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <strong>Português (Brasil)</strong>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Leve o Skydive a qualquer agente de IA.</p>

O OpenSkydive é um projeto independente, sem vínculo com a OpenAI.

OpenSkydive é um módulo de código aberto que permite controlar o Mac por voz com o agente que você já usa. Queremos que usar qualquer agente seja tão natural quanto usar o Skydive. Seu agente mantém o contexto da conversa e recebe texto ou, se houver suporte e você ativar a opção, áudio. Não é preciso outro modelo de linguagem.

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="Escolher as montanhas, centralizar o título e iniciar a apresentação.">
</p>

OpenSkydive 0.7.4 · Retome uma conversa local do Codex ou Claude Code ou conecte um cliente via MCP. [Agent / MCP](../../README.md#bring-your-own-agent)

O app oferece oito idiomas, incluindo chinês simplificado e tradicional. Escolha o idioma em **Ajustes do Sistema → Geral → Idioma e Região → Aplicativos** e reabra o OpenSkydive.

[Arquitetura e organização do código-fonte (em inglês)](../../README.md#architecture) · [Motor de inferência Omni e reprodução offline (em inglês)](../../research/omni/README.md)

## Compilar o aplicativo

Você precisa do macOS 14 ou posterior, do Swift 6 e do SDK do macOS. Para praticar com o teclado, não é preciso ter conta, chave de API ou permissão para gravar a tela.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Experimente na mesa virtual

Abra o espaço de trabalho com ⌘1. Em **Prática**, selecione **Escrever nota** e, durante a digitação, **Clicar na tarefa**. A nota parcial fica visível e a tarefa virtual é marcada.

## Encontre um botão na tela principal

Abra outro terminal na pasta do projeto e execute `Support/test-window`. Deixe o botão **Activate** visível.

1. Em **Ao vivo → Comandos locais**, clique em **Permitir leitura · Apenas prévia**. Digite `指向 Activate`. Se houver uma única correspondência, o assistente vai circular o botão.
2. Para testar um clique real, clique em **Parar**, passe para a janela de teste e volte ao assistente. Marque **Permitir cliques e digitação reais nesta sessão**, inicie a sessão e confira o aplicativo de destino.
3. Digite `点击 Activate`, confira a posição e clique em **Confirmar esta etapa**. Quando aparecer **已点击**, digite `输入 Sky42` e confirme novamente. O terminal deve exibir `matched`.

Cada sessão dura até dois minutos ou seis ações. Clique em **Parar** ou pressione Esc com o assistente em foco. Parar a sessão não desfaz cliques, textos digitados ou solicitações já enviadas.

## Permissões e privacidade

A prévia exige permissão para gravar a tela. Para clicar e digitar, permita também o acesso à Acessibilidade. O uso da voz exige microfone e reconhecimento de fala no aparelho para o idioma do sistema. No modo ao vivo, os comandos locais usam verbos em chinês e reconhecem textos em chinês simplificado e inglês.

Os comandos locais funcionam offline. Para usar um modelo de visão, selecione **Ao vivo → Visão em fluxo** e informe a URL completa de Chat Completions, o nome do modelo e, se necessário, um token. Antes de clicar em **Enviar esta imagem**, confira o destino e a captura da tela principal inteira. O serviço recebe a imagem, a instrução e o histórico de ações, que pode incluir o texto digitado. Cada envio e cada ação exigem confirmações separadas.

## Tempo de reação ao quadrado azul

A OpenAI usa um modelo para localizar o quadrado azul. Os testes locais detectam apenas a cor. Os tempos não são diretamente comparáveis e não medem o desempenho do OpenSkydive.

<p align="center">
  <picture>
    <source type="image/avif" srcset="../blue-grid/blue-traces.avif">
    <img src="../blue-grid/trace-preview.webp" width="840" alt="Seis testes com as posições sucessivas do quadrado azul.">
  </picture>
  <br><sub>As linhas ligam as posições do quadrado no vídeo da OpenAI e nos registros locais. Elas não representam o movimento do cursor.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/blue-grid/blue-traces.mp4">MP4 · 60 fps</a> · <a href="https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538">Gravações originais</a>
</p>

| Fonte | Sistema | Tempo médio de reação |
| --- | --- | ---: |
| Demo da OpenAI | ChatGPT Computer Use | 4.656 ms |
| Demo da OpenAI | Skydive Default | 276 ms |
| Demo da OpenAI | Skydive Fastest | 178 ms |
| Teste local | Nexting MCP | 203,20 ms |
| Teste local | Cua Driver | 117,91 ms |
| Teste local | Nexting Realtime | 26,43 ms |

As médias de 60 segundos no fim do vídeo da OpenAI incluem o tempo de decisão do modelo. Os testes locais usaram o mesmo Mac e a mesma sequência de alvos em uma grade de 16 × 16. Após três acertos de aquecimento, medimos o tempo médio entre o envio do comando de desenho e a chegada do clique correto à janela de teste.

O Nexting MCP detectou uma intervenção manual e parou aos 26,47 s com 130 acertos. O Cua Driver e o Nexting Realtime registraram 507 e 2.237 acertos, respectivamente, em 60 s cada. [Método e dados](https://nexting-ai.github.io/open-skydive/blue-grid/)

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [Como funciona](../voice-demo.md)<br>
<sub>Um comando de voz, três cliques em um app de teste para Mac. Voz sintética e cliente local baseado em regras.</sub>

## Quando estiver longe do Mac

[Controle o Codex ou o Claude Code pelo celular com o Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_pt_br). É um produto independente e não permite retomar sessões do OpenSkydive.

[Conexão de modelos em inglês](../GUIDE.md#connect-a-vision-model) · [Desenvolvimento e testes em inglês](../ARCHITECTURE.md#development) · [Licença MIT](../../LICENSE)

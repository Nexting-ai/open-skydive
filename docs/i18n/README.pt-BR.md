<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <strong>Português (Brasil)</strong>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Leve o Skydive a qualquer agente de IA.</p>

O OpenSkydive é um projeto independente, sem vínculo com a OpenAI.

O OpenSkydive é uma alternativa de código aberto ao OpenAI Skydive. Use comandos locais ou conecte o modelo de visão de sua escolha. Confira onde o assistente vai clicar e mude a instrução enquanto ele digita.

<p align="center">
  <img src="../practice-demo.gif" width="40%" alt="Um novo comando interrompe a digitação de uma nota e ativa o modo Foco na mesa virtual.">
  &nbsp;
  <img src="../live.png" width="40%" alt="Prévia dos comandos locais no modo ao vivo.">
  <br><em>À esquerda, um comando interrompe a digitação. À direita, a prévia do modo ao vivo.</em>
</p>

A versão 0.2.0 ainda não oferece um servidor MCP nem uma interface de linha de comando para que agentes externos controlem o Mac. [Andamento das integrações em inglês](../../README.md#bring-your-own-agent)

O protótipo foi desenvolvido em Swift e SwiftUI. A interface está em chinês simplificado. Os nomes dos botões abaixo aparecem exatamente como no aplicativo.

[Arquitetura e organização do código-fonte (em inglês)](../../README.md#architecture)

## Compilar o aplicativo

Você precisa do macOS 14 ou posterior, do Swift 6 e do SDK do macOS. Para praticar com o teclado, não é preciso ter conta, chave de API ou permissão para gravar a tela.

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Experimente na mesa virtual

Na primeira aba, **实时演练** (prática), digite `point to todo` e pressione Return. O ponteiro azul vai até a tarefa. Digite `click todo` para marcá-la como concluída.

Clique em **写长便签** (escrever uma nota longa) e, enquanto o texto aparece, em **点击专注** (ativar o Foco). A nota fica pela metade e só o controle virtual muda. A configuração do Mac continua igual. Clique em **重置** para recomeçar.

## Encontre um botão na tela principal

Abra outro terminal na pasta do projeto e execute `Support/test-window`. Deixe o botão **Activate** visível.

1. Em **实时协作 → 本机口令**, clique em **同意读取主屏 · 仅预览** (apenas visualizar). Digite `指向 Activate`. Se houver uma única correspondência, o assistente vai circular o botão.
2. Para testar um clique real, clique em **停止**, passe para a janela de teste e volte ao assistente. Marque **本次允许真实点击和打字**, inicie a sessão e confira o aplicativo de destino.
3. Digite `点击 Activate`, confira a posição e clique em **确认执行这一步** (confirmar esta etapa). Quando aparecer **已点击**, digite `输入 Sky42` e confirme novamente. O terminal deve exibir `matched`.

Cada sessão dura até dois minutos ou seis ações. Clique em **停止** ou pressione Esc com o assistente em foco. Parar a sessão não desfaz cliques, textos digitados ou solicitações já enviadas.

## Permissões e privacidade

A prévia exige permissão para gravar a tela. Para clicar e digitar, permita também o acesso à Acessibilidade. O uso da voz exige microfone e reconhecimento de fala no aparelho para o idioma do sistema. No modo ao vivo, os comandos locais usam verbos em chinês e reconhecem textos em chinês simplificado e inglês.

Os comandos locais funcionam offline. Para usar um modelo de visão, selecione **实时协作 → 流式视觉模型** e informe a URL completa de Chat Completions, o nome do modelo e, se necessário, um token. Antes de clicar em **同意发送这一张**, confira o destino e a captura da tela principal inteira. O serviço recebe a imagem, a instrução e o histórico de ações, que pode incluir o texto digitado. Cada envio e cada ação exigem confirmações separadas.

## Tempo de reação ao quadrado azul

A cada acerto, aparece um novo quadrado azul. À esquerda, um modelo localiza o alvo. À direita, o sistema detecta apenas a cor. Os tempos não são diretamente comparáveis e não medem o desempenho do OpenSkydive.

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

| Fonte | Sistema | Tempo médio de reação |
| --- | --- | ---: |
| Demo da OpenAI | ChatGPT Computer Use | 4.656 ms |
| Demo da OpenAI | Skydive Default | 276 ms |
| Demo da OpenAI | Skydive Fastest | 178 ms |
| Teste local | Nexting MCP | 203,20 ms |
| Teste local | Cua Driver | 117,91 ms |
| Teste local | Nexting Realtime | 26,43 ms |

As médias de 60 segundos no fim do vídeo da OpenAI incluem o tempo de decisão do modelo. Os testes locais usaram o mesmo Mac e a mesma sequência de alvos em uma grade de 16 × 16. Após três acertos de aquecimento, medimos o tempo médio entre o envio do comando de desenho e a chegada do clique correto à janela de teste.

O Nexting MCP detectou uma intervenção manual e parou aos 26,47 s com 130 acertos. O Cua Driver e o Nexting Realtime registraram 507 e 2.237 acertos, respectivamente, em 60 s cada. [Método e dados](https://ericshang98.github.io/open-skydive/blue-grid/)

## Quando estiver longe do Mac

[Controle o Codex ou o Claude Code pelo celular com o Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_pt_br). É um produto independente e não permite retomar sessões do OpenSkydive.

[Conexão de modelos em inglês](../GUIDE.md#connect-a-vision-model) · [Desenvolvimento e testes em inglês](../ARCHITECTURE.md#development) · [Licença MIT](../../LICENSE)

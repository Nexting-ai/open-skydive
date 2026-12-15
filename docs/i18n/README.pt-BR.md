<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <a href="README.es.md">Español</a> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <strong>Português (Brasil)</strong>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Leve o Skydive a qualquer agente de IA.</p>

O OpenSkydive é um projeto independente, sem vínculo com a OpenAI.

O OpenSkydive é uma alternativa de código aberto ao OpenAI Skydive. Use comandos locais ou conecte o modelo de visão de sua escolha. Confira onde o assistente vai clicar e mude a instrução enquanto ele digita.

<p align="center">
  <img src="../floating-en.gif" width="760" alt="Um cliente de teste local simula o Claude Code. Antes do envio, a reunião muda de quinta para sexta.">
  <br><sub><a href="https://github.com/Nexting-ai/open-skydive/tree/codex/skydive-localized-preview">Prévia em desenvolvimento</a> · Um cliente de teste local simula o Claude Code. Antes do envio, a reunião muda de quinta para sexta.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/floating-en.mp4">English MP4</a> · <a href="https://nexting-ai.github.io/open-skydive/floating-zh.mp4">中文 MP4</a>
</p>

A versão 0.2.0 ainda não oferece um servidor MCP nem uma interface de linha de comando para que agentes externos controlem o Mac. [Andamento das integrações em inglês](../../README.md#bring-your-own-agent)

O app oferece oito idiomas, incluindo chinês simplificado e tradicional. Escolha o idioma em **Ajustes do Sistema → Geral → Idioma e Região → Aplicativos** e reabra o OpenSkydive.

[Arquitetura e organização do código-fonte (em inglês)](../../README.md#architecture)

## Compilar o aplicativo

Você precisa do macOS 14 ou posterior, do Swift 6 e do SDK do macOS. Para praticar com o teclado, não é preciso ter conta, chave de API ou permissão para gravar a tela.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Experimente na mesa virtual

Na primeira aba, **Prática**, digite `point to todo` e pressione Return. O ponteiro azul vai até a tarefa. Digite `click todo` para marcá-la como concluída.

Clique em **Nota longa** e, enquanto o texto aparece, em **Clicar em Foco**. A nota fica pela metade e só o controle virtual muda. A configuração do Mac continua igual. Clique em **Redefinir** para recomeçar.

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

O Nexting MCP detectou uma intervenção manual e parou aos 26,47 s com 130 acertos. O Cua Driver e o Nexting Realtime registraram 507 e 2.237 acertos, respectivamente, em 60 s cada. [Método e dados](https://nexting-ai.github.io/open-skydive/blue-grid/)

## Quando estiver longe do Mac

[Controle o Codex ou o Claude Code pelo celular com o Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_pt_br). É um produto independente e não permite retomar sessões do OpenSkydive.

[Conexão de modelos em inglês](../GUIDE.md#connect-a-vision-model) · [Desenvolvimento e testes em inglês](../ARCHITECTURE.md#development) · [Licença MIT](../../LICENSE)

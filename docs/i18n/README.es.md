<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <strong>Español</strong> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Controla tu Mac por voz con el agente que ya usas.</h2>

En [Skydive](https://openai.com/index/meet-skydive/), el modelo de ChatGPT recibe audio y vídeo del escritorio en directo. Puedes [cambiar de idea durante la tarea](https://help.openai.com/en/articles/20001745-using-skydive-on-mac-and-windows). OpenSkydive es un proyecto independiente de código abierto que añade voz y herramientas de escritorio a tu conversación. Por defecto, Codex y Claude Code reciben la transcripción local y capturas individuales.

[Configurar el Mac](#mac) · [TypeScript](../../Runtime/README.md) · [Conectar tu agente](../integrate.md) · [Probar Omni sin conexión](../../research/omni/README.md) · [Linux + H200](../../research/omni/DEPLOY.md) · [Pruebas de Skydive](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive)

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="Elegir las montañas, centrar el título e iniciar la presentación.">
</p>

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [Cómo funciona](../voice-demo.md)<br>
<sub>Una orden de voz, tres clics en una app de prueba para Mac. Voz sintética y cliente local basado en reglas.</sub>

## Mac

Necesitas macOS 14 o posterior, Swift 6 y el SDK de macOS. Para practicar con el teclado no hace falta una cuenta, una clave de API ni permiso para grabar la pantalla.

```bash
git clone --depth 1 --branch v0.9.0 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

Abre el espacio de trabajo con ⌘1. En **Práctica**, elige **Escribir nota** y luego **Pulsar tarea** mientras aparece el texto. Se conserva la nota parcial y se marca la tarea virtual.

Las **Acciones rápidas** están activadas por defecto. Con acceso al escritorio, una orden visual puede enviar de inmediato toda la pantalla principal y los controles visibles al proveedor del modelo. Cambia la opción en **Voz** antes de activar el micrófono. Pulsa **Revocar** para seguir hablando sin compartir el escritorio.

Pulsa el nombre del agente en la barra flotante y elige una [conversación sin tareas en curso](../session-link.md#in-the-floating-bar) de Codex o Claude Code. Activa el micrófono y pide una tarea. Si macOS lo solicita, permite la grabación de pantalla y el acceso a las funciones de accesibilidad. Pulsa el micrófono de nuevo para terminar. Las acciones ya realizadas se conservan.

## Conectar tu agente

Incorpora el [módulo experimental de TypeScript](../../Runtime/README.md) a tu sesión. Envía transcripciones parciales y capturas autorizadas para que tu modelo revise el plan mientras hablas. Al recibir el texto definitivo, tu agente debe volver a comprobar los permisos, el foco y el objetivo antes de actuar y registrar el resultado.

Desde la raíz del proyecto, prueba el ejemplo sin conexión con Node.js 22.18 o posterior. Descarta el azul y pulsa solo el botón verde virtual.

```sh
node --experimental-strip-types Runtime/example.ts
```

Con la app para Mac, integra las herramientas de escritorio por [MCP](../integrate.md). Para recibir audio en directo, implementa la [extensión de ACP](../live-agent.md). Las vistas previas en JPEG requieren un permiso aparte. El procesamiento continuo depende del modelo y de tu sistema de inferencia.

[Arquitectura](../../README.md#architecture) · [Agent / MCP](../../README.md#bring-your-own-agent)

## Probar Omni sin conexión

Omni es un prototipo que funciona por separado de la app para Mac. Desde la raíz del proyecto, reproduce una corrección grabada en un teclado virtual con Python 3.11 o posterior. Puedes hacerlo sin GPU ni pesos del modelo.

```sh
cd research/omni
python3 -m openskydive_omni demo
```

El modelo cambió del 6 al 7, pero volvió a pulsar el 7 después de oír «alto». En otra reproducción, el control local bloqueó la segunda pulsación. Para [probar Qwen2.5-Omni con tus propios datos](../../research/omni/DEPLOY.md), usa Linux con una H200.

## Pruebas de Skydive

[OpenAI](https://openai.com/index/meet-skydive/) mide el tiempo desde que aparece información nueva en pantalla hasta el clic correcto. Omni mide desde el final de la voz hasta la pulsación virtual. Los tiempos no son directamente comparables. [Método y límites de las pruebas](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.0/Skydive).

## Cuando estés lejos del Mac

[Gestiona Codex o Claude Code desde el móvil con Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_es). Es un producto independiente y no permite transferir las sesiones de OpenSkydive.

[Conexión de modelos en inglés](../GUIDE.md#connect-a-vision-model) · [Desarrollo y pruebas en inglés](../ARCHITECTURE.md#development) · [Licencia MIT](../../LICENSE)

<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <strong>Español</strong> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

## ¿Puede el modelo cambiar de decisión mientras hablas?

En el experimento Omni de OpenSkydive cambiamos el momento en que **Qwen2.5-Omni-7B** hace sus predicciones. Conservamos los mismos pesos, sin volver a entrenar el modelo. Al recibir nuevos fragmentos de audio y ver los cambios en pantalla, el modelo revisa qué tecla pulsar. La pulsación solo se ejecuta cuando se confirma que has terminado de hablar.

[Código de inferencia y API de Python](../../research/omni/README.md) · [Despliegue en Linux con una H200](../../research/omni/DEPLOY.md) · [Datos y método](https://github.com/Nexting-ai/open-skydive-bench/tree/v0.2.1/Skydive) · [Conectar tu agente](../integrate.md) · [Configurar el Mac](#mac)

Con una sola GPU H200 repetimos tres veces la misma secuencia de cuatro órdenes de voz sintética en mandarín, separadas por 800 ms. Para las órdenes 2 a 4 medimos el tiempo desde el final anotado del habla hasta la pulsación correcta en un teclado numérico virtual. Con las mismas imágenes, **3/9** pulsaciones cumplieron el objetivo de 170 ms al enviar el audio completo al final de la frase y **9/9** con el audio en tiempo real.

En una prueba aparte, el modelo que recibió el audio por fragmentos siguió **3/3** correcciones. Obedeció **0/3** órdenes de parada dadas por separado y pulsó una tecla de más en cada ocasión. No hicimos pruebas en un escritorio real ni una comparación directa con [Skydive](https://openai.com/index/meet-skydive/).

## Recalcular los resultados sin conexión

Con Python 3.11 o posterior puedes volver a puntuar los eventos registrados. Este comando no ejecuta el modelo y no requiere GPU ni pesos.

```sh
git clone --depth 1 --branch v0.2.1 https://github.com/Nexting-ai/open-skydive-bench.git
cd open-skydive-bench
python3 -B Skydive/report.py
```

## Conectar tu agente

Incorpora el [módulo experimental de TypeScript](../../Runtime/README.md) a tu sesión. Envía transcripciones parciales y capturas autorizadas para que tu modelo revise el plan mientras hablas. Al recibir el texto definitivo, tu agente debe volver a comprobar los permisos, el foco y el objetivo antes de actuar y registrar el resultado.

Con la app para Mac, integra las herramientas de escritorio por [MCP](../integrate.md). Para recibir audio en directo, implementa la [extensión de ACP](../live-agent.md). Las vistas previas en JPEG requieren un permiso aparte. El procesamiento continuo depende del modelo y de tu sistema de inferencia.

## Mac

La aplicación para Mac funciona de forma independiente del experimento Omni. De forma predeterminada, Codex y Claude Code reciben transcripciones locales y capturas de pantalla de las herramientas. Necesitas macOS 14 o posterior, Swift 6 y el SDK de macOS.

```bash
git clone --depth 1 --branch v0.9.1 https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

Las **Acciones rápidas** están activadas por defecto. Con acceso al escritorio, una orden visual puede enviar de inmediato toda la pantalla principal y los controles visibles al proveedor del modelo. Cambia la opción en **Voz** antes de activar el micrófono. Pulsa **Revocar** para seguir hablando sin compartir el escritorio.

Pulsa el nombre del agente en la barra flotante y elige una [conversación sin tareas en curso](../session-link.md#in-the-floating-bar) de Codex o Claude Code. Activa el micrófono y pide una tarea. Si macOS lo solicita, permite la grabación de pantalla y el acceso a las funciones de accesibilidad. Pulsa el micrófono de nuevo para terminar. Las acciones ya realizadas se conservan.

[Conexión de modelos en inglés](../GUIDE.md#connect-a-vision-model) · [Desarrollo y pruebas en inglés](../ARCHITECTURE.md#development) · [Licencia MIT](../../LICENSE)

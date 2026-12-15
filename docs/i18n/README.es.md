<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <strong>Español</strong> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Lleva Skydive a cualquier agente de IA.</p>

OpenSkydive es un proyecto independiente sin afiliación con OpenAI.

OpenSkydive es una alternativa de código abierto a OpenAI Skydive. Usa comandos locales o conecta el modelo de visión que prefieras. Comprueba dónde hará clic y cambia de instrucción mientras escribe.

<p align="center">
  <img src="../practice-demo.gif" width="40%" alt="Una orden interrumpe la escritura de una nota y activa el interruptor de concentración del escritorio virtual.">
  &nbsp;
  <img src="../live.png" width="40%" alt="Vista previa de los comandos locales en modo en vivo.">
  <br><em>A la izquierda, una orden interrumpe la escritura. A la derecha, la vista previa del modo en vivo.</em>
</p>

La versión 0.2.0 aún no ofrece un servidor MCP ni una interfaz de línea de comandos para que otros agentes controlen el escritorio. [Estado de las integraciones en inglés](../../README.md#bring-your-own-agent)

Es un prototipo desarrollado en Swift y SwiftUI. La interfaz está en chino simplificado. Esta guía conserva los nombres de los botones tal como aparecen en pantalla.

[Arquitectura y guía del código fuente (en inglés)](../../README.md#architecture)

## Compilar desde el código fuente

Necesitas macOS 14 o posterior, Swift 6 y el SDK de macOS. Para practicar con el teclado no hace falta una cuenta, una clave de API ni permiso para grabar la pantalla.

```bash
git clone https://github.com/ericshang98/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Prueba el escritorio virtual

En la primera pestaña, **实时演练** (Práctica), escribe `point to todo` y pulsa Intro. El puntero azul señalará la tarea. Escribe `click todo` para marcarla como completada.

Pulsa **写长便签** (escribir una nota larga) y, mientras aparece el texto, pulsa **点击专注** (activar la concentración). La nota se quedará a medias. El cambio solo afecta al escritorio virtual. Pulsa **重置** para empezar de nuevo.

## Localiza un botón en la pantalla principal

Abre otra terminal en el directorio del proyecto y ejecuta `Support/test-window`. Deja visible el botón **Activate**.

1. En **实时协作 → 本机口令**, pulsa **同意读取主屏 · 仅预览** (solo vista previa). Introduce `指向 Activate`. Si solo hay una coincidencia, aparecerá un círculo alrededor del botón.
2. Para probar un clic real, pulsa **停止**, pasa a la ventana de prueba y vuelve al asistente. Activa **本次允许真实点击和打字**, inicia la sesión y comprueba la aplicación de destino.
3. Introduce `点击 Activate`, revisa la posición y pulsa **确认执行这一步** (confirmar este paso). Cuando veas **已点击**, introduce `输入 Sky42` y vuelve a confirmar. La terminal debería mostrar `matched`.

Cada sesión dura hasta dos minutos o seis acciones. Pulsa **停止** o, si el asistente tiene el foco, Esc. Detener la sesión no deshace los clics, el texto introducido ni las solicitudes enviadas.

## Permisos y privacidad

La vista previa requiere permiso de grabación de pantalla. Para hacer clic o escribir también debes conceder el de accesibilidad. La voz requiere acceso al micrófono y al reconocimiento de voz en el dispositivo para el idioma del sistema. En modo en vivo, los comandos locales usan verbos en chino y reconocen etiquetas en chino simplificado e inglés.

Los comandos locales funcionan sin conexión. Para usar un modelo de visión, selecciona **实时协作 → 流式视觉模型** e introduce la URL completa de Chat Completions, el nombre del modelo y, si se necesita, el token. Antes de pulsar **同意发送这一张**, revisa el destino y la captura de toda la pantalla principal. El servicio recibe esa imagen, la instrucción y el historial de acciones, que puede incluir texto escrito. Cada envío y cada acción se aprueban por separado.

## Tiempo de reacción al cuadrado azul

Cada acierto hace aparecer un nuevo cuadrado azul. A la izquierda lo localiza un modelo y a la derecha se detecta solo el color. Los tiempos no son directamente comparables y no miden el rendimiento de OpenSkydive.

https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538

| Fuente | Sistema | Tiempo medio de reacción |
| --- | --- | ---: |
| Demo de OpenAI | ChatGPT Computer Use | 4656 ms |
| Demo de OpenAI | Skydive Default | 276 ms |
| Demo de OpenAI | Skydive Fastest | 178 ms |
| Prueba local | Nexting MCP | 203,20 ms |
| Prueba local | Cua Driver | 117,91 ms |
| Prueba local | Nexting Realtime | 26,43 ms |

Las medias de 60 segundos que aparecen al final del vídeo de OpenAI incluyen el tiempo de decisión del modelo. Las pruebas locales usaron el mismo Mac y la misma secuencia de objetivos en una cuadrícula de 16 × 16. Tras tres aciertos de práctica, medimos el tiempo medio desde el envío de la orden de dibujo hasta que la ventana recibió el clic correcto.

Nexting MCP detectó una intervención manual y se detuvo a los 26,47 s con 130 aciertos. Cua Driver y Nexting Realtime registraron 507 y 2237 aciertos respectivamente en 60 s cada uno. [Método y datos](https://ericshang98.github.io/open-skydive/blue-grid/)

## Cuando estés lejos del Mac

[Gestiona Codex o Claude Code desde el móvil con Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_es). Es un producto independiente y no permite transferir las sesiones de OpenSkydive.

[Conexión de modelos en inglés](../GUIDE.md#connect-a-vision-model) · [Desarrollo y pruebas en inglés](../ARCHITECTURE.md#development) · [Licencia MIT](../../LICENSE)

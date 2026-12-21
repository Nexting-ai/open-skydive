<h1 align="center"><img src="../openskydive.png" width="36" height="36" align="middle" alt=""> OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <strong>Español</strong> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Lleva Skydive a cualquier agente de IA.</p>

OpenSkydive es un proyecto independiente sin afiliación con OpenAI.

OpenSkydive es un módulo de código abierto que permite controlar el Mac por voz con tu agente habitual. Queremos que usar cualquier agente resulte tan natural como usar Skydive. Tu agente conserva la conversación y recibe texto o, si es compatible y lo activas, audio. No necesitas otro modelo de lenguaje.

<p align="center">
  <img src="../floating-en.gif?v=voice-control" width="820" alt="Elegir las montañas, centrar el título e iniciar la presentación.">
</p>

OpenSkydive 0.7.4 · Retoma una conversación local de Codex o Claude Code o conecta un cliente por MCP. [Agent / MCP](../../README.md#bring-your-own-agent)

La app admite ocho idiomas, incluido el chino simplificado y tradicional. Elige el idioma en **Ajustes del Sistema → General → Idioma y región → Aplicaciones** y vuelve a abrir OpenSkydive.

[Arquitectura y guía del código fuente (en inglés)](../../README.md#architecture) · [Motor de inferencia Omni y reproducción sin conexión (en inglés)](../../research/omni/README.md)

## Compilar desde el código fuente

Necesitas macOS 14 o posterior, Swift 6 y el SDK de macOS. Para practicar con el teclado no hace falta una cuenta, una clave de API ni permiso para grabar la pantalla.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Prueba el escritorio virtual

Abre el espacio de trabajo con ⌘1. En **Práctica**, elige **Escribir nota** y luego **Pulsar tarea** mientras aparece el texto. Se conserva la nota parcial y se marca la tarea virtual.

## Localiza un botón en la pantalla principal

Abre otra terminal en el directorio del proyecto y ejecuta `Support/test-window`. Deja visible el botón **Activate**.

1. En **En vivo → Comandos locales**, pulsa **Permitir lectura · Solo vista previa**. Introduce `指向 Activate`. Si solo hay una coincidencia, aparecerá un círculo alrededor del botón.
2. Para probar un clic real, pulsa **Parar**, pasa a la ventana de prueba y vuelve al asistente. Activa **Permitir clics y escritura reales en esta sesión**, inicia la sesión y comprueba la aplicación de destino.
3. Introduce `点击 Activate`, revisa la posición y pulsa **Confirmar este paso**. Cuando veas **已点击**, introduce `输入 Sky42` y vuelve a confirmar. La terminal debería mostrar `matched`.

Cada sesión dura hasta dos minutos o seis acciones. Pulsa **Parar** o, si el asistente tiene el foco, Esc. Detener la sesión no deshace los clics, el texto introducido ni las solicitudes enviadas.

## Permisos y privacidad

La vista previa requiere permiso de grabación de pantalla. Para hacer clic o escribir también debes conceder el de accesibilidad. La voz requiere acceso al micrófono y al reconocimiento de voz en el dispositivo para el idioma del sistema. En modo en vivo, los comandos locales usan verbos en chino y reconocen etiquetas en chino simplificado e inglés.

Los comandos locales funcionan sin conexión. Para usar un modelo de visión, selecciona **En vivo → Visión en directo** e introduce la URL completa de Chat Completions, el nombre del modelo y, si se necesita, el token. Antes de pulsar **Enviar esta imagen**, revisa el destino y la captura de toda la pantalla principal. El servicio recibe esa imagen, la instrucción y el historial de acciones, que puede incluir texto escrito. Cada envío y cada acción se aprueban por separado.

## Tiempo de reacción al cuadrado azul

OpenAI usa un modelo para localizar el cuadrado azul. Las pruebas locales solo detectan el color. Los tiempos no son directamente comparables ni miden el rendimiento de OpenSkydive.

<p align="center">
  <picture>
    <source type="image/avif" srcset="../blue-grid/blue-traces.avif">
    <img src="../blue-grid/trace-preview.webp" width="840" alt="Seis pruebas con las posiciones sucesivas del cuadrado azul.">
  </picture>
  <br><sub>Las líneas unen las posiciones del cuadrado en el vídeo de OpenAI y en los registros locales. No muestran el recorrido del cursor.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/blue-grid/blue-traces.mp4">MP4 · 60 fps</a> · <a href="https://github.com/user-attachments/assets/3c469547-fd6f-4b2a-9b20-f2936860f538">Grabaciones originales</a>
</p>

| Fuente | Sistema | Tiempo medio de reacción |
| --- | --- | ---: |
| Demo de OpenAI | ChatGPT Computer Use | 4656 ms |
| Demo de OpenAI | Skydive Default | 276 ms |
| Demo de OpenAI | Skydive Fastest | 178 ms |
| Prueba local | Nexting MCP | 203,20 ms |
| Prueba local | Cua Driver | 117,91 ms |
| Prueba local | Nexting Realtime | 26,43 ms |

Las medias de 60 segundos que aparecen al final del vídeo de OpenAI incluyen el tiempo de decisión del modelo. Las pruebas locales usaron el mismo Mac y la misma secuencia de objetivos en una cuadrícula de 16 × 16. Tras tres aciertos de práctica, medimos el tiempo medio desde el envío de la orden de dibujo hasta que la ventana recibió el clic correcto.

Nexting MCP detectó una intervención manual y se detuvo a los 26,47 s con 130 aciertos. Cua Driver y Nexting Realtime registraron 507 y 2237 aciertos respectivamente en 60 s cada uno. [Método y datos](https://nexting-ai.github.io/open-skydive/blue-grid/)

[English video](https://nexting-ai.github.io/open-skydive/floating-en.mp4?v=voice-control) · [中文视频](https://nexting-ai.github.io/open-skydive/floating-zh.mp4?v=voice-control) · [Cómo funciona](../voice-demo.md)<br>
<sub>Una orden de voz, tres clics en una app de prueba para Mac. Voz sintética y cliente local basado en reglas.</sub>

## Cuando estés lejos del Mac

[Gestiona Codex o Claude Code desde el móvil con Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_es). Es un producto independiente y no permite transferir las sesiones de OpenSkydive.

[Conexión de modelos en inglés](../GUIDE.md#connect-a-vision-model) · [Desarrollo y pruebas en inglés](../ARCHITECTURE.md#development) · [Licencia MIT](../../LICENSE)

<h1 align="center">OpenSkydive</h1>

<p align="center">
  <a href="../../README.md">English</a> · <a href="../../README.zh-CN.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.ja.md">日本語</a> · <a href="README.ko.md">한국어</a> · <strong>Español</strong> · <a href="README.fr.md">Français</a> · <a href="README.de.md">Deutsch</a> · <a href="README.pt-BR.md">Português (Brasil)</a>
</p>

<h2 align="center">Bring Skydive to Any AI Agent.</h2>

<p align="center">Lleva Skydive a cualquier agente de IA.</p>

OpenSkydive es un proyecto independiente sin afiliación con OpenAI.

OpenSkydive es una alternativa de código abierto a OpenAI Skydive. Usa comandos locales o conecta el modelo de visión que prefieras. Comprueba dónde hará clic y cambia de instrucción mientras escribe.

<p align="center">
  <img src="../floating-en.gif" width="760" alt="Un cliente de prueba local simula Claude Code. Antes del envío, la reunión pasa del jueves al viernes.">
  <br><sub><a href="https://github.com/Nexting-ai/open-skydive/tree/codex/skydive-localized-preview">Versión en desarrollo</a> · Un cliente de prueba local simula Claude Code. Antes del envío, la reunión pasa del jueves al viernes.</sub>
  <br><a href="https://nexting-ai.github.io/open-skydive/floating-en.mp4">English MP4</a> · <a href="https://nexting-ai.github.io/open-skydive/floating-zh.mp4">中文 MP4</a>
</p>

La versión 0.2.0 aún no ofrece un servidor MCP ni una interfaz de línea de comandos para que otros agentes controlen el escritorio. [Estado de las integraciones en inglés](../../README.md#bring-your-own-agent)

La app admite ocho idiomas, incluido el chino simplificado y tradicional. Elige el idioma en **Ajustes del Sistema → General → Idioma y región → Aplicaciones** y vuelve a abrir OpenSkydive.

[Arquitectura y guía del código fuente (en inglés)](../../README.md#architecture)

## Compilar desde el código fuente

Necesitas macOS 14 o posterior, Swift 6 y el SDK de macOS. Para practicar con el teclado no hace falta una cuenta, una clave de API ni permiso para grabar la pantalla.

```bash
git clone https://github.com/Nexting-ai/open-skydive.git
cd open-skydive
Support/build-app
open .build/OpenSkydive.app
```

## Prueba el escritorio virtual

En la primera pestaña, **Práctica**, escribe `point to todo` y pulsa Intro. El puntero azul señalará la tarea. Escribe `click todo` para marcarla como completada.

Pulsa **Nota larga** y, mientras aparece el texto, pulsa **Pulsar Enfoque**. La nota se quedará a medias. El cambio solo afecta al escritorio virtual. Pulsa **Restablecer** para empezar de nuevo.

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

Nexting MCP detectó una intervención manual y se detuvo a los 26,47 s con 130 aciertos. Cua Driver y Nexting Realtime registraron 507 y 2237 aciertos respectivamente en 60 s cada uno. [Método y datos](https://nexting-ai.github.io/open-skydive/blue-grid/)

## Cuando estés lejos del Mac

[Gestiona Codex o Claude Code desde el móvil con Nexting](https://nexting.ai/?utm_source=github&utm_medium=referral&utm_campaign=openskydive&utm_content=readme_es). Es un producto independiente y no permite transferir las sesiones de OpenSkydive.

[Conexión de modelos en inglés](../GUIDE.md#connect-a-vision-model) · [Desarrollo y pruebas en inglés](../ARCHITECTURE.md#development) · [Licencia MIT](../../LICENSE)

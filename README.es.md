# Dotcha

**Your Dot just got eyes.**

[English](README.md) · [한국어](README.ko.md) · [日本語](README.ja.md) · [简体中文](README.zh-Hans.md) · **Español**

Dotcha te permite llamar a tu Dot personal de ChatGPT desde unas Ray-Ban Meta. Durante la llamada puedes hacer una foto, enviarla con una pregunta al mismo chat y escuchar la respuesta por las gafas. También puedes llamar solo con el iPhone o usar la cámara de las gafas sin iniciar sesión.

- **[Instalar Dotcha con TestFlight](https://testflight.apple.com/join/cP6KPUeH)** — Abre la invitación pública en un iPhone con iOS 26.5 o posterior. Puedes usar la demo sin conexión y hacer llamadas de voz, incluso por Bluetooth, sin invitación de Meta.
- **[Solicitar una invitación a la beta de Meta](https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform)** — Solo hace falta para usar la cámara de las gafas. Indica en el formulario privado el correo que usas en Meta AI. Si recibes la invitación por correo, acéptala.

**[Guía de instalación desde el código fuente con Xcode](docs/installation/INSTALL.es.md)** · [Instrucciones para un agente de IA](docs/installation/INSTALL.es.md#ai) · [Solución de problemas](docs/installation/INSTALL.es.md#fix) · [Licencia de uso personal](LICENSE)

| Inicio | Llamada | Revisión de la foto |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/es/home.png" width="260" alt="Inicio con el guiño que indica que puedes llamar y el botón de opciones">](docs/screenshots/es/home.png) | [<img src="docs/screenshots/es/call.png" width="260" alt="Controles para hacer una foto, silenciar el micrófono y colgar">](docs/screenshots/es/call.png) | [<img src="docs/screenshots/es/review.png" width="260" alt="Vista previa de la foto y edición de la pregunta">](docs/screenshots/es/review.png) |

*Capturas de la compilación 60 en el simulador de iOS con gafas simuladas y datos de ejemplo. La versión de TestFlight puede ser distinta.* [Ampliar las pantallas](https://incago.github.io/?lang=es#tour)

Toca **Llamar a [nombre]** para llamar o el botón de al lado para abrir **Opciones de llamada**. Con **Hacer foto** puedes editar la pregunta antes de enviarla. Si activas el modo manos libres y **Enviar con el botón de las gafas**, una pulsación breve del botón superior envía la foto al instante, incluso con el iPhone bloqueado.

> Dotcha es un proyecto independiente y experimental. Las llamadas y las preguntas con foto utilizan interfaces web no oficiales de ChatGPT que pueden cambiar o dejar de funcionar. Necesitas conexión a internet y una cuenta con llamadas habilitadas para tu Dot personal. Puedes usar tu sesión de ChatGPT sin una clave de la API de OpenAI.

<a name="idioma"></a>

## Idioma, icono e informe de diagnóstico

| Ajustes | Idioma y comando de voz | Informe de diagnóstico · Compilación 60 |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/es/settings.png" width="260" alt="Ajuste para sincronizar el icono de inicio">](docs/screenshots/es/settings.png) | [<img src="docs/screenshots/es/language.png" width="260" alt="Selección de español con el ejemplo Mira con mis gafas">](docs/screenshots/es/language.png) | [<img src="docs/screenshots/es/report.png" width="260" alt="Dos pulsaciones breves, una solicitud de captura y un mensaje aceptado">](docs/screenshots/es/report.png) |

**¿Por qué solo se envió una foto si pulsé dos veces?** Antes de volver a llamar, abre **Velocidad y batería → Ver informe de diagnóstico**. En el ejemplo, la app detectó ambas pulsaciones. La segunda llegó mientras se subía la primera foto, así que Dotcha registró **Captura o envío en curso** y omitió la segunda captura. Sigue el número **#1** en la cronología desde la solicitud hasta la confirmación del archivo adjunto. El recuento del botón excluye los comandos de voz.

A partir de la compilación 59, abre **Ajustes → Idioma** en Dotcha. Elige español, inglés, coreano, japonés o chino simplificado, o selecciona **Usar idioma del iPhone** para seguir la preferencia de iOS para Dotcha. Verás un ejemplo de orden de cámara en el idioma elegido. ChatGPT y Meta AI tienen sus propios ajustes de idioma.

Cuando puedas llamar a Dot, la nube te guiñará un ojo en la app. Activa **Ajustes → Sincronizar icono de inicio** para ver el mismo guiño en la pantalla de inicio. iOS muestra un aviso al cambiar el icono. Desactiva la sincronización para restaurar el icono original.

## Instalación

Si instalaste Dotcha con TestFlight, puedes omitir los pasos de Xcode que siguen.

Necesitas un Mac con Xcode y un iPhone o simulador con iOS 26.5 o posterior. El proyecto utiliza Swift 6 y se ha compilado con Xcode 27.3.

```sh
git clone https://github.com/incago/Dotcha.git
cd Dotcha
cp -n Config/Local.xcconfig.example Config/Local.xcconfig
open Dotcha.xcodeproj
```

1. **Prueba en el simulador.** Espera a que Xcode descargue las dependencias. Elige el esquema **Dotcha** y un simulador de iPhone. Pulsa **⌘R**, toca **Conectar cámara**, confirma el enlace simulado y pulsa el disparador para ver una imagen de prueba.
2. **Configura la firma.** En Xcode, inicia sesión en Settings → Apple Accounts con tu cuenta de desarrollador de Apple. En `Config/Local.xcconfig`, asigna a `DEVELOPMENT_TEAM` el ID de tu equipo y a `APP_BUNDLE_ID` un identificador único de dominio inverso. Las pruebas de firma se realizaron con un equipo del Apple Developer Program de pago. Mantén en privado la configuración local, los certificados y las credenciales.
3. **Instala en el iPhone.** Comprueba el equipo y la firma automática en Signing & Capabilities. Conserva el esquema `dotglasses://`. Conecta y desbloquea el iPhone, confirma que confías en el Mac y activa el [modo de desarrollador de Apple](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) si se solicita. Selecciona el iPhone como destino y pulsa **⌘R**.
4. **Elige la conexión.** El esquema **Dotcha** da prioridad a Wi-Fi Aware. Si el perfil de firma no admite esa función, prueba el punto de acceso de las gafas con **Dotcha-SoftAP**. Ambos usan el mismo identificador, por lo que cada instalación sustituye a la anterior.

## Conecta las gafas y haz una foto

1. Ponte las gafas, activa Bluetooth y Wi-Fi y enlázalas en Meta AI. Con **TestFlight**, acepta la invitación de Meta y deja desactivado el modo de desarrollador de las gafas. **Solo si compilaste con Xcode**, sigue la [guía de Meta](https://wearables.developer.meta.com/docs/develop/) para registrarte, dar de alta la app y vincular tu cuenta cuando se solicite. Activa el modo de desarrollador de las gafas en Meta AI. Es independiente del que activaste en el iPhone.
2. En Dotcha, abre **Configurar cámara de las gafas · Opcional** y toca **Registrar gafas en Meta AI**, autoriza la conexión y vuelve a la app. Si ya ves **Conectar cámara**, continúa.
3. Con la pantalla desbloqueada, elige **Vista previa** y toca **Conectar cámara**. Autoriza el acceso a Bluetooth, la red local y la cámara de las gafas. Si aparece un código de Wi-Fi Aware, toca **Continuar** e introdúcelo cuando iOS lo pida.
4. Cuando veas **Cámara lista**, pulsa el disparador. Toca **Guardar en Fotos** para conservar el original. La cámara por sí sola no envía fotos a ChatGPT. Antes de llamar, cierra la foto y detén la cámara con el botón inferior derecho.

## Llama a Dot y pregunta por una foto

<details>
<summary>Ver las pantallas de inicio de sesión y llamada</summary>

| Iniciar sesión | Antes de llamar |
| :---: | :---: |
| <img src="docs/screenshots/es/sign-in.png" width="240" alt="Iniciar sesión"> | <img src="docs/screenshots/es/ready.png" width="240" alt="Antes de llamar"> |

</details>

1. Toca **Iniciar sesión en ChatGPT**. Comprueba la dirección, inicia sesión y espera a que termine de cargar `chatgpt.com`. Si tu Dot no aparece automáticamente, toca **Cargar mi Dot**. Comprueba el nombre en la pantalla de inicio. Para abrir las opciones sin llamar, toca el icono de controles deslizantes junto al botón de llamada.
2. Selecciona las gafas como salida de audio del iPhone. Toca **Llamar a [nombre]** y permite el acceso al micrófono. Cuando veas **En llamada**, comprueba dónde se oye el sonido. Usa el micrófono para silenciarte y el teléfono rojo para colgar.
3. Escribe un número en un papel. Durante la llamada, toca **Hacer foto**, escribe «¿Qué número ves?» y elige **Enviar foto** o **Descartar**. Si sales de la app antes de confirmar, se borra la vista previa. **Mensaje aceptado** indica que el servicio recibió el mensaje. Escucha la respuesta o consulta el chat para comprobar el resultado.
4. Para una sola petición hablada, toca **Preguntar por voz** y elige **Revisar antes** o **Enviar esta foto ya**. Di «Mira con mis gafas» en los siguientes siete segundos.

## Manos libres y mando de las gafas

Activa **Captura rápida** en **Ajustes → Fotos manos libres** o en **Velocidad y batería → Fotos manos libres**. Cuando pides una foto, Dotcha abre la vista previa, solicita una sola foto JPEG al recibir el primer fotograma y, por defecto, cierra la cámara al recibir la foto. Solo envía la foto y la pregunta a tu Dot. No repite la toma automáticamente. Desactiva la opción para leer texto pequeño en alta resolución. El tamaño de envío y las fotos manuales se ajustan por separado.

**Mantener la cámara conectada** aparece al activar la captura rápida y está desactivado por defecto. Por defecto, la cámara se abre con la primera solicitud. Durante los 60 segundos posteriores a cada foto recibida, la vista previa sigue llegando al iPhone incluso si está bloqueado. Así puedes reutilizar la conexión, aunque aumenta el consumo de batería. Dotcha no guarda el vídeo ni lo envía a Dot. **Cerrar cámara ahora** cierra la vista previa sin cambiar la preferencia. También se cierra al silenciar el micrófono, desactivar el modo manos libres o terminar la llamada.

Activa **Preparar la primera foto** en **Mantener la cámara conectada** antes de llamar. Está desactivado por defecto. Si el modo manos libres se inicia automáticamente al llamar desde las gafas, se abre la vista previa incluso con el iPhone bloqueado. Si llamas desde la app, activa el modo manos libres durante la llamada. Los tres tonos indican que el micrófono está listo. Comprueba el mensaje **Cámara lista** en pantalla. Si pides una foto antes, se toma al llegar el primer fotograma. Sin petición, la vista previa se cierra tras 60 segundos de espera sin tomar ni enviar fotos.

**Enviar con el botón de las gafas** es experimental y está desactivado por defecto. Actívalo en los ajustes de manos libres. Durante una llamada en modo manos libres, espera al aviso del botón y pulsa brevemente una vez el botón superior. Dotcha toma una foto nueva y la envía sin revisión al Dot actual para que la describa, incluso con el iPhone bloqueado. No importa fotos de la galería. Prueba primero sin preparar la primera foto. Algunos dispositivos pausan la vista previa en lugar de enviar la pulsación. Si el botón estaba listo, Dotcha intenta restablecer la escucha una vez en las mismas gafas. Cuando reaparezca el aviso verde, pulsa una vez más. Si no vuelve, toca **Reconectar el botón de captura** en la llamada o usa un comando de voz. Consulta las pausas y las pulsaciones omitidas en el diagnóstico de voz y botones. Una pausa, una pulsación larga o doble y las pulsaciones durante un envío no activan otra captura en Dotcha.

Durante una llamada con las gafas registradas, activa el micrófono y toca **Activar manos libres → Permitir con pantalla bloqueada**. Autoriza el reconocimiento de voz. Espera a oír tres tonos cortos antes de bloquear el iPhone.

| Qué decir | Qué sucede |
| --- | --- |
| Mira con mis gafas | Hace una foto y la envía de inmediato junto con la frase reconocida. |
| ¿Qué es esto? | Espera el tono de confirmación y di «Haz una foto» en diez segundos para enviar una foto con la pregunta original. Guarda silencio hasta que venza el plazo para cancelar. |
| Desactiva el manos libres | Detiene la escucha de órdenes y desactiva el inicio automático. |

Un tono corto indica que se ha pedido la foto y dos que se ha aceptado el mensaje. El iPhone reconoce las órdenes en el dispositivo y puede reaccionar a voces cercanas. El audio de la llamada sigue llegando a Dot. Silenciar el micrófono o colgar detiene el modo manos libres.

Si apagas el mando, seguirá apagado al reiniciar la app. En espera continua sin límite, puedes quitarte las gafas durante horas. La espera se reanuda al volver a ponerte las mismas gafas y recuperar su salida de audio. Si elegiste un temporizador, se respeta el vencimiento original. La reconexión no inicia llamadas ni toma fotos. El inicio automático del manos libres se conserva al volver a ponerte las gafas o abrir la app. Solo se aplica a las llamadas desde el mando con las mismas gafas, salida Bluetooth y conversación de Dot. Para borrar el ajuste, desactiva el inicio automático o el mando, o silencia el micrófono o desactiva el manos libres durante una llamada desde el mando. Si no oyes el tono, pausa la música y abre Dotcha.

Al cargar tu Dot por primera vez se activa **Mando de gafas**. Al volver a iniciar la app, si la sesión sigue activa y el Dot coincide, se restablece la conexión sin llamar. La espera predeterminada es **Sin límite**. Si eliges otra duración, se conserva. Detén otras reproducciones, selecciona las gafas conectadas como salida de audio y permite el uso del micrófono. Para cambiar la duración, apaga el mando desde la pantalla de inicio, elige 10, 30 o 60 minutos o Sin límite y vuelve a encenderlo. Si quieres, habilita **Inicio automático de manos libres** para esas gafas y ese Dot. Dos toques llaman y otros dos cuelgan. Espera un tono largo y uno corto antes de volver a llamar. Durante la espera, tres toques alternan entre espera continua y una sola llamada. **El botón de pista siguiente del centro de control también puede llamar.** Apaga el mando antes de reproducir música o vídeo.

### Recuperar la espera sin abrir la app

En los ajustes de Dotcha, toca **Conexión automática de las gafas → Configurar automatización en Atajos**. Sigue los pasos, abre Atajos con el botón y ve a Automatización. El historial muestra el último resultado del atajo, incluso si se ejecutó manualmente. No confirma que exista una automatización. Al borrar el historial también se borra el resultado.

Tras actualizar, abre Dotcha una vez y escucha el tono de espera sin límite. En **Atajos → Automatización → + → Bluetooth**, elige tus gafas y selecciona la ejecución inmediata al conectarse. Añade **Conexión automática de las gafas** de Dotcha y guarda la automatización. Esta acción reanuda la espera sin abrir la app. La otra acción, **Llamar a Dot**, inicia una llamada.

«Restaurar el control de las gafas» ahora se llama «Conexión automática de las gafas». Si usabas la acción eliminada «Preparar mando de gafas», conserva el activador Bluetooth y sustituye esa acción por **Conexión automática de las gafas**.

Solo hace falta configurarlo una vez. Si las gafas siguen conectadas al quitártelas, Dotcha depende de la señal de uso de Meta. Si iOS no activa la app o el bloqueo impide leer el Dot guardado, desbloquea el iPhone y abre Dotcha. Si apagaste el mando, se queda apagado. En los ajustes, **Historial de restauración del control** permite consultar y borrar los últimos 20 eventos. Los avisos de recuperación que requieren atención se limitan a uno cada 15 minutos.

## Ajustes, problemas y privacidad

- Durante la llamada, toca **···** arriba a la derecha para ver el diagnóstico de la conexión y los comandos de voz.
- Desde la compilación 60, abre **Velocidad y batería → Ver informe de diagnóstico** antes de la siguiente llamada. Compara las pulsaciones breves recibidas con las solicitudes de captura, las fotos recibidas y los mensajes aceptados. Las señales que no llegan a la app no se pueden contar. La cronología numera las solicitudes de fotos en manos libres y conserva hasta 400 eventos en memoria. Revisa el informe antes de compartirlo. No incluye fotos, audio, conversaciones ni nombres de dispositivos.
- **Ajustes → Fotos manos libres → Envío de fotos** permite elegir el lado largo de las fotos enviadas en manos libres. Estándar usa 1.600 px y Ahorro, 1.280 px. Las preguntas manuales usan Estándar. Consulta los tiempos en **Velocidad y batería**.
- Si la vista previa vuelve al estado de inicio o espera, Dotcha aguarda hasta 1,2 segundos dentro del plazo original de 60 segundos. Abre el registro de la foto anterior para ver cuánto duró la conexión y si se reutilizó. **Verificación del chat durante la captura** indica cuánto tiempo coincidió la comprobación del chat con la preparación de la foto.
- Abre una foto para consultar el tiempo hasta recibir las cabeceras, la lectura del cuerpo y la verificación, tanto para el archivo como para el mensaje. Si aparecen dos tiempos adicionales bajo las cabeceras, ya están incluidos en ese intervalo. El tiempo hasta el primer byte incluye el envío y la espera del servidor. El ahorro de JPEG indica cuánto se redujo el archivo con la misma resolución y el mismo ajuste de calidad.
- Si la cámara no conecta, revisa **Diagnóstico de conexión** y el permiso de red local. Detén la cámara y prueba Vista previa. El enlace Wi-Fi Aware por sí solo no confirma la ruta de una foto.
- Si falla el manos libres, revisa el micrófono, el audio Bluetooth y la disponibilidad del reconocimiento de español en el dispositivo. Puedes hacer la foto y escribir la pregunta a mano. Ante un error 403, comprueba el acceso de la cuenta. Para 409, busca una llamada activa. Para 429, revisa los límites de uso.
- Si no sabes si se envió la foto, comprueba el chat antes de repetir la operación. Para borrar la sesión local y la selección de Dot, cuelga y toca **… → Desvincular**. Las fotos y los mensajes enviados permanecen en ChatGPT. Omite códigos, identificadores y fotos privadas al comunicar un problema.

[Pruebas](README.md#tests) · [Órdenes en todos los idiomas](README.md#go-hands-free) · [Créditos y licencias](README.md#acknowledgments)

## Licencia

La [licencia de uso personal de Dotcha](LICENSE) te permite estudiar, modificar, compilar y usar Dotcha para fines personales y no comerciales. Puedes conservar la identidad visual original en tus compilaciones personales y compartir los enlaces oficiales al repositorio y a la beta.

Necesitas [permiso previo por escrito](https://github.com/incago/Dotcha/issues) para usar Dotcha con fines comerciales, redistribuir el código o las compilaciones incluso de forma gratuita, enviar la aplicación a una tienda o a TestFlight, o usar el nombre, el logotipo, el icono o el personaje de la nube de Dotcha como marca de otro producto. Estas condiciones también se aplican a las versiones modificadas.

Se mantienen los derechos de consultar el repositorio y crear un fork en GitHub, las condiciones de la beta oficial de TestFlight y las licencias de terceros. En caso de discrepancia, prevalece la licencia original en inglés.

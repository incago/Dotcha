# Instala Dotcha en tu iPhone

[English](INSTALL.md) · [한국어](INSTALL.ko.md) · [日本語](INSTALL.ja.md) · [简体中文](INSTALL.zh-Hans.md) · **Español**

[← Dotcha](../../README.es.md) · [Instrucciones para un agente de IA](#ai) · [Solución de problemas](#fix) · [Actualizaciones](#update)

- **[Instalar Dotcha con TestFlight](https://testflight.apple.com/join/cP6KPUeH)** — Abre la invitación pública en un iPhone con iOS 26.5 o posterior. Puedes usar la demo sin conexión y hacer llamadas de voz, incluso por Bluetooth, sin invitación de Meta.
- **[Solicitar una invitación a la beta de Meta](https://docs.google.com/forms/d/e/1FAIpQLSfWemoO_KLKE5WG-9-0KbGAySxcpRIiV8aL3QQ4lAUMMjlI5Q/viewform)** — Solo hace falta para usar la cámara de las gafas. Indica en el formulario privado el correo que usas en Meta AI. Si recibes la invitación por correo, acéptala.

## Guía de instalación desde el código fuente con Xcode

Con **Xcode** en un Mac puedes convertir los archivos de GitHub en una app para tu iPhone. No necesitas saber programar. El repositorio de GitHub, el proyecto de Xcode y la app del iPhone se llaman **Dotcha**.

## 1. Elige qué quieres probar

| Objetivo | Qué necesitas | Hasta dónde seguir |
| --- | --- | --- |
| Explorar la interfaz y simular una foto gratis | Mac, internet y Xcode con un simulador de iPhone | Paso 2 |
| Instalar en tu teléfono | Lo anterior, cable USB de datos, iPhone con iOS 26.5 o posterior y equipo de Apple con los permisos necesarios | Paso 4 |
| Llamar a tu Dot | App instalada y una cuenta que ya permita llamar a un Dot personal en ChatGPT | Paso 5 |
| Usar la cámara de las gafas | App instalada, Ray-Ban Meta compatibles y Meta AI. Para usar solo la cámara no necesitas iniciar sesión en ChatGPT | Paso 6 |

**Tiempo y coste.** Reserva aproximadamente una hora para el primer intento. Es una estimación. Las descargas, el alta y las actualizaciones pueden tardar más. Prueba el simulador antes de pagar.

- Los perfiles de instalación de un [Personal Team gratuito][accounts] caducan a los siete días. Además, ambas configuraciones de Dotcha requieren **Hotspot** y **Access WiFi Information**, que la [tabla de Apple][caps] excluye de la modalidad gratuita. Para instalar en el iPhone usa un equipo de pago con esos permisos. El [Apple Developer Program][price] cuesta 99 USD al año en Estados Unidos. Comprueba si ya tienes acceso a un equipo y consulta el precio local.
- Dotcha usa tu sesión de ChatGPT mediante una interfaz web no oficial. Se aplican los límites de tu cuenta y los cambios en el servicio pueden afectar a la conexión. No necesitas una clave de API adicional. Instalar la app no habilita las llamadas a Dot en tu cuenta.

## 2. Descarga los archivos y prueba el simulador

1. En el iPhone mira **Ajustes → General → Información → Versión de iOS**. En el Mac abre ** → Acerca de este Mac** y compara tu versión de macOS con la [tabla de compatibilidad de Xcode][compat]. Instala [Xcode][xcode] desde el Mac App Store. Este proyecto se ha compilado con Xcode 27.1. Ábrelo, revisa las condiciones e instala el soporte para iOS. Para probar el simulador instala también un entorno de iOS 26.5 o posterior en **Xcode → Settings → Components**.
2. En la [página del proyecto][repo] pulsa el botón verde **Code → Download ZIP**. Haz doble clic en el ZIP en Descargas. Mueve la carpeta extraída `Dotcha-main` a un lugar fácil de recordar. Dentro verás `Config` junto a `Dotcha.xcodeproj`.
3. Abre `Dotcha.xcodeproj` con doble clic. Acepta solo proyectos de confianza. Espera a que Xcode descargue Meta Wearables DAT 1.2.0 y WebRTC 159.0.0. No tienes que añadirlos a mano.
4. Para probar la app, en la barra superior de Xcode elige **Dotcha** como esquema (la configuración que se ejecutará) y un iPhone simulado como destino. Pulsa ▶ o **⌘R**. Toca **Conectar cámara**, confirma el enlace simulado y pulsa el disparador. Si ves una foto con barras de colores, funciona. Pulsa ■ en Xcode para detener la prueba.

<details>
<summary>Alternativa con Git para facilitar las actualizaciones</summary>

Puedes usar este método en lugar del ZIP. Pulsa **⌘Espacio**, busca Terminal y ábrelo. Si aún no tienes una carpeta Dotcha en tu carpeta de inicio, ejecuta una vez este comando.

```sh
cd ~ && git clone https://github.com/incago/Dotcha.git
```

Pulsa **⇧⌘H** en Finder, entra en `Dotcha` y abre el archivo del proyecto indicado arriba.

</details>

**¿Prefieres ayuda de un agente de IA?** Tras la descarga, usa las [instrucciones para copiar](#ai). Si prefieres hacerlo tú, sigue con los pasos 3 y 4.

## 3. Configura tu firma

Apple usa la firma para comprobar quién ha creado la app y qué funciones puede utilizar.

1. Añade tu cuenta de Apple en **Xcode → Settings → Apple Accounts** (o **Accounts**). Si necesitas inscribirte, revisa las [condiciones de Apple][price]. Entra en tu [cuenta de desarrollador][apple] y abre **Membership details**. Copia el [Team ID de 10 caracteres][team] de un equipo que tengas autorización para usar.
2. Abre **Config** en Finder. Si ya existe `Local.xcconfig`, consérvalo. Si no, selecciona `Local.xcconfig.example`, pulsa **⌘D** para duplicarlo y pulsa Retorno sobre la copia. Llámala `Local.xcconfig` y confirma el cambio de extensión. En **Finder → Ajustes → Avanzado → Mostrar todas las extensiones de archivo** comprueba que no termine en `.txt` ni en `.example`.
3. Abre la copia desde **File → Open** en Xcode. Sustituye **los dos valores** del ejemplo y guarda con **⌘S**.

```xcconfig
DEVELOPMENT_TEAM = YOUR_TEAM_ID
APP_BUNDLE_ID = com.youralias.dotcha7k42
```

En la primera línea pega tu Team ID. La segunda identifica tu app de forma única. Sustituye `youralias` y `7k42` por tu propia combinación de letras y números, sin espacios. Para actualizar conserva ambos valores anteriores. Mantén `dotglasses://` sin cambios. Git ignora este archivo, pero podría incluirse si comprimes toda la carpeta. No lo compartas.

4. Pulsa el icono azul del proyecto **Dotcha** en la barra lateral de Xcode. En **TARGETS → Dotcha → Signing & Capabilities** comprueba que **Automatically manage signing** esté activado y que el equipo y el Bundle ID sean correctos. Si ves los valores de ejemplo, comprueba el nombre del archivo y vuelve a abrir el proyecto. No guardes datos personales en la configuración compartida.

## 4. Instala Dotcha en el iPhone

1. Desbloquea el iPhone y conéctalo por USB. Pulsa **Confiar** solo si confías en ese Mac. Elige tu iPhone físico como destino en Xcode para iniciar el enlace. Si hace falta, abre [**Xcode → Open Developer Tool → Device Hub**][hub] o **Window → Devices and Simulators**.
2. En el iPhone entra en **Ajustes → Privacidad y seguridad → Modo de desarrollador**. Puede que la opción solo aparezca tras iniciar el enlace. Lee el [aviso de seguridad de Apple][pair], activa el modo y reinicia el teléfono. Confirma la activación e introduce el código en el propio iPhone.
3. Vuelve a comprobar el esquema **Dotcha** y el iPhone de destino. Pulsa **⌘R**. La [firma automática][run] puede registrar el teléfono y crear el perfil de aprovisionamiento que permite ejecutar esta versión.
4. Cuando veas **Dotcha** y *Your Dot just got eyes.* en el teléfono, la instalación habrá terminado. Pulsa ■ en Xcode, desconecta el cable y abre Dotcha desde la pantalla de inicio. Para verificar la instalación no hace falta iniciar sesión ni llamar.

| Antes de iniciar sesión | Tu Dot | Antes de llamar |
| :---: | :---: | :---: |
| <img src="../screenshots/es/sign-in.png" width="205" alt="Antes de iniciar sesión"> | <img src="../screenshots/es/home.png" width="205" alt="Tu Dot"> | <img src="../screenshots/es/ready.png" width="205" alt="Antes de llamar"> |

*Ejemplos del simulador. En lugar de Luna aparecerá el nombre de tu Dot.*

A partir de la compilación 59, toca el engranaje en la pantalla de inicio y abre **Ajustes → Idioma**. El ejemplo de comando de voz cambia según el idioma elegido.

## 5. Conecta tu Dot

Toca **Iniciar sesión en ChatGPT**, comprueba la dirección e inicia sesión. Al volver a `chatgpt.com`, espera a que termine la carga y pulsa **Cargar mi Dot**. Si el teclado tapa el botón, toca **Listo** junto a la dirección. Comprueba el nombre en la pantalla de inicio. **Mando de gafas** se activa por defecto y puede pedir acceso al micrófono. **Llamar a [nombre]** llama de inmediato. El icono de controles deslizantes abre las opciones sin llamar. Para escuchar por las gafas, elígelas primero como salida de audio en el Centro de control. Cuelga con el botón rojo.

## 6. Configura las gafas si las vas a usar

1. Enlaza las gafas en **Meta AI**, activa Bluetooth y Wi-Fi y comprueba que figuren como conectadas. Ponte las gafas y mantén el teléfono desbloqueado.
2. Entra en el [Wearables Developer Center][meta] con la cuenta vinculada a Meta AI. Sigue las [instrucciones de inicio][dat] para registrarte como desarrollador, revisar las condiciones y crear una organización o vincular cuentas si se solicita. Si debes crear un proyecto, usa tu organización, selecciona iOS e introduce tu Bundle ID y `dotglasses://` en los campos correspondientes. En esta [configuración de desarrollo][registration] deja `MetaAppID` en `0` y `ClientToken` vacío. No hacen falta credenciales de producción ni un canal de distribución.
3. En **Meta AI → Ajustes → tus gafas conectadas → Developer Mode** activa el interruptor y espera si se reinician. Este [ajuste de las gafas][mode] es independiente del modo de desarrollador del iPhone. Los menús pueden variar según la versión.
4. En la pantalla de inicio de Dotcha, abre **Configurar cámara de las gafas · Opcional** y toca **Registrar gafas en Meta AI**, autoriza la conexión y vuelve. Si ya ves **Conectar cámara**, omite el registro. Selecciona **Vista previa → Conectar cámara**. Permite el acceso a Bluetooth, la red local y la cámara de las gafas. Introduce el código Wi-Fi Aware solo en el teléfono. **Cámara lista** confirma la conexión. Prueba con un objeto sin datos privados y detén la cámara antes de llamar.
5. Al usar solo la cámara, las fotos no se envían a ChatGPT. Durante una llamada, una orden de voz puede enviar una foto directamente. Lee primero la [guía de llamadas y del mando](../../README.es.md). Para usar el mando, deja la app en segundo plano. **Pista siguiente** en el Centro de control también puede iniciar una llamada.

<a name="fix"></a>

## Solución de problemas

| Problema | Qué probar primero |
| --- | --- |
| No aparece el iPhone o el modo de desarrollador | Desbloquea, prueba un cable de datos e inicia el enlace en Xcode. Revisa el soporte de iOS en Components. |
| `Failed to register bundle identifier` | En la primera instalación elige un ID más distintivo. Si actualizas, verifica antes el equipo y el ID originales. |
| `No profiles` o `Signing requires a development team` | Revisa el archivo local, la membresía, los acuerdos pendientes y la firma automática. Vuelve a seleccionar el teléfono. |
| Falta el permiso de Wi-Fi Aware | Elige **Dotcha-SoftAP** y ejecuta de nuevo. Usa el punto de acceso de las gafas, sigue necesitando permisos de pago y sustituye la instalación. Para volver, ejecuta **Dotcha**. |
| Falló la descarga de paquetes | Revisa la conexión y vuelve a resolver las versiones en **File → Packages**. Conserva las versiones fijadas. |
| Falta el modo de las gafas o falla el registro | Revisa la cuenta vinculada, Meta AI y el firmware. Vuelve a conectar las gafas y revisa el interruptor y la [guía de Meta][dat]. |
| No aparece Dot o no funciona el micrófono | Comprueba la cuenta y el espacio personal en ChatGPT. Espera a que cargue la página. Para el micrófono abre **Ajustes → Apps → Dotcha**. |

Para otros errores, pulsa **⌘5** en Xcode. Comparte solo el primer error relevante tras ocultar rutas personales, identificadores y credenciales.

<a name="update"></a>

## Actualizaciones

Conserva la carpeta original. Con **ZIP**, extrae la nueva versión en otra carpeta y copia únicamente tu `Config/Local.xcconfig` a la nueva carpeta `Config`. Con **Git**, escribe `cd` y un espacio en Terminal, arrastra la carpeta del proyecto y pulsa Retorno. Ejecuta la primera línea. Usa la segunda solo si la única línea de salida es `## main...origin/main`. Si hay cambios, consérvalos y pide ayuda.

```sh
git status --short --branch
```

```sh
git pull --ff-only
```

Abre el proyecto actualizado y repite el paso 4 con el mismo equipo e ID. Si la firma caduca, también puedes volver a compilar e instalar. No borres primero la app instalada. Comprueba la versión en **Ajustes → General → Almacenamiento del iPhone → Dotcha** si aparece.

<a name="ai"></a>

## Instrucciones para un agente de IA

Abre la carpeta descargada con un agente de confianza que pueda usar los archivos y Xcode en tu Mac, como Codex o Claude Code. Pega el bloque siguiente. Un chat sin acceso al Mac solo podrá orientarte. Revisa los permisos solicitados. Encárgate personalmente de contraseñas, códigos, autorizaciones de confianza y pagos.

```text
Ayúdame a instalar Dotcha en mi iPhone conectado al Mac. Explícame cada paso manual en español sencillo.
Lee docs/installation/INSTALL.es.md y README.es.md. Comprueba Xcode, el soporte de iOS, la firma y el teléfono físico. Pregúntame si hay dudas sobre el equipo o el dispositivo.
Conserva mis cambios y la instalación existente. En el repositorio solo puedes crear o editar Config/Local.xcconfig. Si falta, copia el ejemplo. Respeta los ID existentes y ayúdame a elegir uno único si es la primera vez. Si usé Git, comprueba que ignore el archivo. Si usé el ZIP, revisa .gitignore sin inicializar Git. No muestres ni subas valores personales, credenciales, ID de dispositivos ni registros sin filtrar.
Yo iniciaré sesión, confirmaré la confianza y activaré el modo de desarrollador. No pagues, contrates membresías, revoques certificados, borres la app, cambies capacidades, actualices dependencias ni hagas commit o push.
Compila Dotcha.xcodeproj con el esquema Dotcha, Debug y firma automática. Si solo falla Wi-Fi Aware, explica SoftAP y pide permiso antes de cambiar. Si no puedes continuar, explica el primer error y el siguiente paso seguro.
Verifica la firma y el Bundle ID, instala en el teléfono indicado y confirma el nombre Dotcha y su versión desde el dispositivo. Distingue entre simulador e instalación real. Déjame a mí el inicio de sesión en ChatGPT, las llamadas, las fotos y los envíos.
```

[repo]: https://github.com/incago/Dotcha
[xcode]: https://apps.apple.com/app/xcode/id497799835
[compat]: https://developer.apple.com/xcode/system-requirements/
[accounts]: https://developer.apple.com/help/account/basics/about-your-developer-account/
[caps]: https://developer.apple.com/help/account/reference/supported-capabilities-ios/
[price]: https://developer.apple.com/help/account/membership/program-enrollment/
[apple]: https://developer.apple.com/account/
[team]: https://developer.apple.com/help/glossary/team-id/
[pair]: https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device
[hub]: https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub
[run]: https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices
[meta]: https://wearables.developer.meta.com/
[dat]: https://wearables.developer.meta.com/docs/develop/
[mode]: https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/.cursor/rules/debugging.mdc#L30-L36
[registration]: https://github.com/meta/meta-wearables-dat-ios/blob/0b53e63aa8f2d45127d1887e8a425dd5236e3bf5/.cursor/rules/permissions-registration.mdc#L130-L136

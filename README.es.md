# PredatorControl

<img src="app/icon-preview.png" width="128" alt="Icono de PredatorControl">

[English](README.md) · [Português](README.pt-BR.md) · **Español**

Lo que PredatorSense y Acer Care Center hacen en Windows, para el **Acer Predator Helios 300
(PH315-53)** con macOS en un Hackintosh: iluminación del teclado, ventiladores, tecla turbo y
salud de la batería, desde la barra de menús. Sin pedir contraseña. (Antes se llamaba PredatorRGB.)

### Rendimiento y ventiladores
- Perfiles: **Silencioso** (curva de ventilador personalizada), **Equilibrado** (automático del
  firmware, como en Windows) y **Turbo** (ventiladores al máximo, tecla turbo encendida), además
  de tus propios perfiles con velocidad fija o una curva que dibujas arrastrando los puntos (o con
  los botones de ajuste, que funcionan con VoiceOver)
- La **tecla turbo** funciona: cambia a un perfil y vuelve (Turbo por defecto), recorre los
  perfiles o no hace nada. Un aviso en pantalla muestra el nombre del perfil
- Seguridad: con velocidades personalizadas, si la CPU llega a 95 °C los ventiladores van al
  máximo hasta que baje de 85 °C. Si la app se cierra o falla, el driver devuelve los
  ventiladores a automático
- Lecturas de velocidad y temperatura, con gráficos de la última hora
- Temperatura de la CPU en la barra de menús y notificación si la CPU se mantiene muy caliente (opcionales)

### Iluminación del teclado
- Un color para todas las zonas o un color por zona
- Efectos del teclado (firmware): Respiración, Neón, Onda, Desplazamiento, Zoom (velocidad, brillo, dirección)
- Efectos animados (generados por la app): Arcoíris, Onda arcoíris, Ciclo de colores, Respiración
  con varios colores, Estroboscopio, Policía, Aurora, Fuego, Vela, Océano, Atardecer, Lámpara de
  lava, Latido, Escáner, Destellos, Ping-pong, Medidor de CPU, Medidor de batería, Hora del día
- Efectos de música (macOS 14.2+): espectro, pulso de graves, arcoíris al ritmo, vúmetro.
  Reaccionan a cualquier sonido que suene en el Mac. macOS pide el permiso de **Grabación de audio
  del sistema** solo la primera vez que eliges uno; el audio se analiza en directo y nunca se guarda
- Ajustes guardados, que se pueden vincular a los perfiles de rendimiento
- Ligero: los modos estático y del teclado envían un solo comando y usan 0% de CPU; las animaciones
  solo envían las zonas que cambiaron, con fotogramas por segundo ajustables

### Batería
- **Limitar la carga al 80 %** (modo de salud de la batería de Acer): enchufado durante mucho
  tiempo, la batería se queda al 80 % y el portátil funciona con el adaptador de corriente, lo que
  reduce el desgaste
- Calibración de la batería guiada
- Carga, capacidad máxima comparada con la original y temperatura

### Automatizaciones
- Perfil según la fuente de alimentación (por ejemplo, Silencioso con batería y Equilibrado con el adaptador)
- Perfil mientras una app esté abierta (por ejemplo, Turbo mientras un juego o Xcode estén abiertos)
- Teclado apagado en inactividad o cuando la pantalla está en reposo; brillo menor con batería

### Y también
- Un menú de verdad en la barra de menús (lecturas, perfiles, ajustes de iluminación,
  Ajustes… ⌘,) y una ventana de Ajustes con los paneles General, Iluminación, Rendimiento,
  Automatizaciones, Batería y Acerca de
- El icono de la barra de menús se puede ocultar; vuelve a abrir la app desde Aplicaciones para
  llegar a los Ajustes
- Funciona con la app Atajos y scripts mediante URLs, por ejemplo
  `open predatorcontrol://profile/Quiet`, `predatorcontrol://turbo`,
  `predatorcontrol://lights/off`, `predatorcontrol://lights/<nombre del ajuste>`
- En inglés, portugués (Brasil) y español (sigue el idioma del sistema)
- Vuelve a aplicar la iluminación y el perfil al iniciar sesión y después del reposo
- Herramienta de línea de comandos `predatorctl`

Probado en: **Predator PH315-53, macOS 26 (Tahoe), OpenCore**. Otros portátiles Acer
Predator/Nitro con teclado de 4 zonas que tengan la misma interfaz WMI probablemente funcionen:
el driver busca la interfaz, no el nombre del modelo. Abre una issue con tu modelo y el resultado.

## Cómo funciona

Los portátiles Acer exponen estas funciones mediante interfaces WMI en ACPI (GUID de juegos
`7A4DDFE7-5B5D-40B4-8595-4408E0CC7F56`, GUID de batería `79772EC5-04B1-4BFD-843C-61E7F77B6CC9`,
GUID de eventos `676AA15E-6A47-4D9F-A2CC-1E6D18D14026`). macOS no es compatible con WMI, así que:

- **`PredatorWMI.kext`** se conecta al dispositivo WMI de ACPI (`PNP0C14`) cuya tabla `_WDG`
  incluye esos GUID, encuentra los métodos en tiempo de ejecución (sin parchear la DSDT), reenvía
  el evento de la tecla turbo a la app y ofrece un cliente pequeño. Solo acepta una lista cerrada
  de métodos: iluminación, sensores, modos y velocidades de los ventiladores, salud y calibración
  de la batería y una consulta de solo lectura de los perfiles de la plataforma. El overclock y el
  resto se rechazan. Un vigilante devuelve los ventiladores a automático si el programa que fijó
  velocidades personalizadas deja de responder o se cierra.
- **PredatorControl.app** (SwiftUI, barra de menús) y **`predatorctl`** (línea de comandos) envían
  los comandos.

## Requisitos

- macOS 13 o posterior, Intel (x86_64)
- SIP con **Kext Signing desactivado** (kext sin firmar). La mayoría de los Hackintosh ya lo
  tienen, por ejemplo `csr-active-config` = `03000000`. Compruébalo con `csrutil status`.

## Instalación

Descarga la última versión (o compílala, ver abajo), abre Terminal en esa carpeta y ejecuta:

```
sudo ./install.sh
```

Después:

1. **Ajustes del Sistema → Privacidad y seguridad → Seguridad**: haz clic en **Permitir** para la
   extensión del sistema PredatorWMI (o "desarrollador desconocido").
2. **Reinicia.**
3. Abre **PredatorControl** desde Aplicaciones. Su icono (una tecla con un destello) aparece en la
   barra de menús.
4. Opcional: en **Ajustes → General**, activa **Abrir al iniciar sesión**.

Si actualizas desde PredatorRGB: el instalador elimina la app y el comando antiguos, y se
conservan tu iluminación y tus ajustes guardados.

El driver está en `/Library/Extensions`, no en tu EFI, así que nunca toca la configuración de
OpenCore. Actualizar el driver requiere volver a permitirlo y reiniciar; actualizar la app, no.

### Desinstalar

```
sudo ./uninstall.sh
```

y reinicia. Si alguna vez el driver impide un arranque normal, inicia en Modo seguro y elimina
`/Library/Extensions/PredatorWMI.kext`.

### Alternativa: inyectar con OpenCore (avanzado)

También puedes copiar `PredatorWMI.kext` a `EFI/OC/Kexts` y añadirlo en `Kernel → Add`
(`ExecutablePath` `Contents/MacOS/PredatorWMI`, `PlistPath` `Contents/Info.plist`). Así no hay
que aprobar nada, pero un error en `config.plist` puede impedir el arranque: guarda una copia de
tu EFI.

## Línea de comandos

```
predatorctl info                                  # estado (solo lectura)
predatorctl static 255 0 0                        # todas las zonas en rojo
predatorctl static 0 0 255 2                      # zona 2 en azul
predatorctl zones 255,0,0 0,255,0 0,0,255 160,0,255
predatorctl effect 3 5 100                        # onda, velocidad 5, brillo 100
predatorctl effect 1 4 100 1 0 255 0              # respiración verde
predatorctl off
predatorctl sensors                               # velocidad de los ventiladores y temperaturas
predatorctl fans auto|max
predatorctl battery                               # estado del límite de carga y la calibración
predatorctl battery limit on|off                  # dejar de cargar al 80 %
predatorctl battery calibrate on|off
```

Modos: 1 respiración, 2 neón, 3 onda, 4 desplazamiento, 5 zoom.
Dirección: 1 de derecha a izquierda, 2 de izquierda a derecha. El color se aplica a respiración,
desplazamiento y zoom. Las velocidades personalizadas y los perfiles solo están en la app: el
driver devuelve los ventiladores a automático en cuanto se cierra el programa que los fijó.

## Compilar

Requiere Xcode (headers de Kernel.framework y Swift).

```
make
```

Genera `build/PredatorWMI.kext`, `build/PredatorControl.app` y `build/predatorctl`.

## Bienvenido al club

Si estás leyendo esto, probablemente ya eres parte del club: la GPU dedicada de tu PH315-53 se
quemó, tu portátil gamer fue degradado a "PC del trabajo" y, en un
momento de fe, pensaste: *"si ya no sirve para jugar, que por lo menos sea un Mac"*.

La GPU puede haber muerto, pero **el RGB no puede morir**. Es la última señal de vida del gamer
que lleva dentro. Y como todo el mundo sabe que el RGB da más FPS, tu portátil sigue firme como un
auténtico **gamer de oficina**: hojas de cálculo en ultra, correos a 144 Hz y videollamadas con
las luces al máximo.

Bienvenido al club.

## Créditos

Los protocolos WMI vienen de proyectos de Linux, basados en el driver `acer-wmi` del kernel:
[acer-predator-turbo-and-rgb-keyboard-linux-module](https://github.com/JafarAkhondali/acer-predator-turbo-and-rgb-keyboard-linux-module),
de JafarAkhondali y colaboradores (iluminación), el driver `acer-wmi` oficial del kernel
(ventiladores y sensores) y [acer-wmi-battery](https://github.com/frederik-h/acer-wmi-battery), de
Frederik Harwath (salud de la batería). No se copió código; este proyecto usa la licencia GPL.

## Licencia

GPL-3.0. Consulta [LICENSE](LICENSE).

Sin garantía: la app se comunica con el controlador del portátil a través de ACPI, con los mismos
comandos que PredatorSense y Acer Care Center y con límites de seguridad. Úsala bajo tu propia
responsabilidad.

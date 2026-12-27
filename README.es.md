<div align="center">

<img src="assets/brand/flutify_logo_1024.png" width="112" alt="Flutify" />

# Flutify

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Русский](README.ru.md) · [Español](README.es.md) · [Français](README.fr.md) · [فارسی](README.fa.md)

Cliente de Spotify de terceros y multiplataforma, creado con **Flutter + Rust (`flutify_core`)** · Windows (x64 / ARM64) · Android · macOS · iOS · Linux

[Descargar](https://github.com/is-hp-is-mad/Flutify/releases)

[![Versión estable](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?label=Release&color=2ea44f&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases/latest)
[![Beta](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-beta&label=Beta&color=1f6feb&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)
[![Self-Test](https://img.shields.io/github/v/release/is-hp-is-mad/Flutify?include_prereleases&sort=date&filter=*-selftest&label=Self-Test&color=d97706&cacheSeconds=300)](https://github.com/is-hp-is-mad/Flutify/releases)

</div>

---

## ✨ Funciones principales

### 🎧 Música y biblioteca
- **Un solo inicio de sesión para explorarlo todo**: basta con iniciar sesión una vez en la página oficial de Spotify dentro de la aplicación, y la sesión y los tokens se mantienen al día automáticamente. Incluye inicio, descubrimiento (WatchFeed), búsqueda, listas, álbumes, artistas, programas y episodios de pódcast, y portadas animadas Canvas
- **Canciones completas mientras se descargan**: compatible con Widevine (Windows WebView2 / Android Media3 / Linux Chrome), FairPlay (macOS / iOS) y descifrado en streaming a nivel de protocolo, con normalización automática del volumen según los datos de sonoridad de cada archivo (ReplayGain), fundido entre canciones y reanudación en el mismo punto tras reiniciar
- **Cola de reproducción de dos niveles**: «Reproducir a continuación» (cola manual) y «De la lista o el álbum» (cola de contexto), con modo aleatorio, repetición de la lista y repetición de una canción
- **Copia de seguridad de listas para varias cuentas**: permite vincular varias cuentas de Spotify y guardar por separado las canciones que te gustan y las listas guardadas de cada una. Los archivos se escriben de forma atómica y puedes marcar solo algunos elementos para importarlos y combinarlos en la cuenta actual. En cada copia se comprueba sin iniciar sesión si cada lista es pública y se marca: las públicas se importan por su ID y las demás con las canciones guardadas

### 📝 Letras
- **Varias fuentes con traducciones alineadas**: primero se obtienen las letras sincronizadas oficiales y, si faltan, se completan automáticamente desde [LRCLIB](https://lrclib.net). De forma opcional, puedes activar las traducciones de la comunidad de QQ Music / NetEase Music, alineadas con precisión a la línea de tiempo, y convertir entre chino simplificado y tradicional por grupos de palabras
- **Modo inmersivo e integración con el escritorio**: fondo fluido al estilo de Apple con animación de enfoque línea a línea, letras inmersivas en el escritorio (`F11`) y letras integradas en la barra de tareas de Windows
- **Super lyrics (superletras)**: la pantalla completa muestra solo la letra, con un estilo ajustable, y puede verse a la vez en otros monitores y en la pantalla trasera de los móviles Xiaomi (`Shift+F11`, consulta la [explicación](docs/SUPER_LYRICS.md))

### 📡 Spotify Connect
- **Control en ambos sentidos**: basado en Dealer WebSocket y el protocolo `connect-state/v1`, permite controlar otros dispositivos de la misma cuenta y también registrar este dispositivo como reproductor para que otros lo encuentren y lo controlen. El estado y el progreso de la reproducción se sincronizan en ambos sentidos
- **Nombre de dispositivo personalizado**: en los ajustes puedes cambiar el nombre con el que este dispositivo aparece en Connect

### 🎨 Apariencia, interacción y red
- **Materiales y temas**: puedes elegir entre dos materiales, MD3E (Material 3 Expressive) y cristal de luz suave (Hyper Glass), con fondos oscuro, claro y negro puro. El color de énfasis puede seguir automáticamente la portada del álbum
- **Diseño adaptable y atajos**: diseño de tres columnas en el escritorio que, al estrechar la ventana, cambia automáticamente a la interfaz móvil con barra inferior flotante. Compatible con los controles multimedia del sistema (SMTC / MPRIS / MediaSession / pantalla de bloqueo), atajos dentro de la aplicación y atajos globales personalizados
- **Rutas de red y gestión de la caché**: compatible con el proxy del sistema o un proxy HTTP manual, grupos de conexiones HTTP/2 en Rust aislados por tarea y, de forma opcional, el proxy inverso HTTPS `FlutifyPS` con cambio automático según el país o la región de salida de la red. En el escritorio, las cachés de audio, portadas y letras se pueden mover a carpetas distintas y se limpian automáticamente según el límite
- **Actualizaciones desde la aplicación**: permite buscar e instalar actualizaciones de los canales `self-test` / `beta` / `release`

---

## 🏗️ Arquitectura

Flutify usa una arquitectura por capas: **capa de presentación en Flutter + puertos de servicios de dominio con alta cohesión + backend principal en Rust** (consulta [CODE_STANDARDS.md](docs/CODE_STANDARDS.md) para ver la dirección de las dependencias y las normas):

| Capa | Directorio | Responsabilidad |
|---|---|---|
| **Composición y arranque** | `lib/app/`, `lib/bootstrap/` | La raíz de composición crea todos los estados y conecta las funciones entre sí; al arrancar se construyen los servicios reales o los de autoprueba |
| **Interfaz y estado** | `lib/ui/`, `lib/providers/`, `lib/theme/`, `lib/l10n/` | Interfaz adaptable, renderizado de temas y cristal, textos de la interfaz y coordinación del estado de reproducción / biblioteca / Connect |
| **Servicios y puertos** | `lib/services/` | Módulos independientes para almacenamiento (`storage/`), control de reproducción (`playback/`), copia de seguridad (`backup/`), página anfitriona EME en loopback (`eme/`), Connect, letras, etc. |
| **Núcleo en Rust** | `rust/flutify_core/` | Mediante `flutter_rust_bridge` ofrece un cliente HTTP/2 unificado con aislamiento de proxy por solicitud, renovación single-flight de la sesión y los tokens TOTP, el protocolo AP (DH/Shannon/Mercury/AudioKey), descarga simultánea por segmentos, codificación y descodificación de Protobuf/Pathfinder/WatchFeed/LRC/OpenCC y operaciones atómicas con los archivos de caché y copia de seguridad |

---

## 📦 Instalación

Descarga desde [Releases](https://github.com/is-hp-is-mad/Flutify/releases) el paquete de tu plataforma:

| Plataforma | Instalador / archivo comprimido | Descripción |
|---|---|---|
| **Windows x64** | `*-windows-x64-setup.exe` o `*-windows-x64.zip` | Versión con instalador o versión portátil que solo hay que descomprimir. Incluye las bibliotecas de MSVC; la reproducción necesita WebView2 Runtime (incluido de forma predeterminada en Windows 11) |
| **Windows ARM64** | `*-windows-arm64-setup.exe` o `*-windows-arm64.zip` | Versión nativa ARM64, con instalador o portátil |
| **Android** | `*-android-arm64-v8a.apk` | La adecuada para la gran mayoría de los móviles. Si no conoces la arquitectura, puedes elegir `*-android-universal.apk` |
| **macOS** | `*-macos.zip` | Incluye reproducción con FairPlay EME. No tiene firma Developer ID ni certificación (notarización) de Apple; consulta las [notas de macOS](docs/MACOS.md) |
| **iOS 15+ (solo versiones de autoprueba)** | `*-ios-unsigned.ipa` | Sin firmar: hay que firmarlo con tu propia cuenta de Apple para instalarlo. Aún no se ha verificado del todo en un dispositivo real; consulta las [notas de iOS](docs/IOS.md) |
| **Linux** | `*-linux-x64.deb` o `*-linux-x64.tar.gz` | En Debian/Ubuntu usa el `.deb` (`sudo apt install ./Flutify-*-linux-x64.deb`). Necesita `libmpv`, y la reproducción de canciones completas usa el Chrome/Chromium del sistema (con Widevine); consulta las [notas de Linux](docs/LINUX.md) |

**HarmonyOS (compatibilidad de prueba, API 17+)**: la compatibilidad con HarmonyOS está en fase de prueba y es posible que no funcione. Releases no ofrece ningún paquete para HarmonyOS; tienes que compilarlo y firmarlo tú mismo antes de instalarlo. Los pasos están en las [notas de HarmonyOS](docs/HARMONYOS.md).

### Primeros pasos
1. Al abrir la aplicación por primera vez, entra en «Settings → Log in» (ajustes → iniciar sesión) e inicia sesión en la página oficial de Spotify que se abre.
2. Si tu red no puede conectarse directamente a Spotify, configura el proxy del sistema o un proxy HTTP manual en «Settings → Network» (ajustes → red), o activa «Spotify gateway» (proxy inverso de Spotify) junto con la detección automática de la región (usa `https://cloudflare.com/cdn-cgi/trace` para determinar el país o la región de salida).
3. En el escritorio, en «Settings → Storage & backup» (ajustes → almacenamiento y copia de seguridad) puedes cambiar por separado las carpetas de caché de audio, portadas y letras (al cambiarlas, la caché anterior se puede mover automáticamente).

---

## 🌐 Servicio propio opcional

[FlutifyPS](https://github.com/is-hp-is-mad/FlutifyPS) es un proxy inverso HTTPS opcional para Flutify que puedes alojar tú mismo. Cubre la API de Spotify, la descarga de contenido multimedia y las conexiones de Connect. Si tu red puede acceder directamente a Spotify, no hace falta desplegarlo.

> [!WARNING]
> **Se sabe que usar Cloudflare como proxy inverso conlleva una probabilidad altísima de que Spotify bloquee la cuenta. Ten cuidado al usar un proxy inverso.**

Para desplegarlo, consulta la [guía de despliegue y conexión de FlutifyPS](https://github.com/is-hp-is-mad/FlutifyPS#部署). Después, introduce la dirección HTTPS y las credenciales en «Settings → Network → Spotify gateway».

---

## 🧪 Limitaciones conocidas

- **macOS**: no tiene firma Developer ID ni notarización, así que la primera vez hay que permitir su apertura en «Privacidad y seguridad» del sistema.
- **iOS**: el paquete no está firmado, así que el iPhone no lo instala directamente. Las apps firmadas con una cuenta de Apple gratuita deben volver a firmarse a los 7 días; consulta las [notas de iOS](docs/IOS.md).
- **Linux**: no incluye WebView. La reproducción de canciones completas depende de que Google Chrome / Chromium (con Widevine) y `libmpv` estén instalados en el equipo, y en algunos escritorios las funciones de la bandeja del sistema y la barra de tareas son limitadas; consulta las [notas de Linux](docs/LINUX.md).
- **HarmonyOS (compatibilidad de prueba)**: es posible que no funcione. Puedes iniciar sesión en la página web de Spotify dentro de la aplicación (aún sin probar en un dispositivo real); si no funciona, introduce `sp_dc` manualmente. El modo de reproducción predeterminado no puede reproducir canciones cifradas, solo audio sin cifrar (como algunos pódcast), y las superletras todavía no se pueden mostrar por separado en otras pantallas; consulta las [notas de HarmonyOS](docs/HARMONYOS.md).

Si tienes algún problema, puedes abrir un [Issue](https://github.com/is-hp-is-mad/Flutify/issues).

---

## ⚠️ Descargo de responsabilidad

- Este proyecto es un cliente de terceros no oficial y **no tiene ninguna relación con Spotify AB**. `Spotify` es una marca registrada de Spotify AB.
- Este proyecto es solo para aprendizaje, investigación e intercambio de conocimientos. El uso de clientes de terceros puede infringir los términos de servicio de Spotify. **Existe el riesgo de que se restrinja la cuenta, por lo que se recomienda usar una cuenta secundaria**. Cada usuario asume las consecuencias de su uso.
- Este proyecto no proporciona ni almacena audio ni contenido protegido por derechos de autor. Todos los datos proceden de la propia cuenta de Spotify del usuario y de fuentes públicas de letras.
- Apoya la música legal y suscríbete a Spotify Premium.

---

## 📄 Licencia y desarrollo

- Licencia: [MIT License](LICENSE). Los avisos de los componentes de terceros incluidos están en [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- Guía de desarrollo y compilación: consulta [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md).

## 🙏 Agradecimientos

Gracias a la comunidad de <a href="https://linux.do">LINUX DO</a> por sus comentarios y su apoyo.

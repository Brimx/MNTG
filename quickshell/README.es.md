# MNTG en Qt 6 y Quickshell

[English](README.md)

La revisión actual separa la barra en espacios, reloj y estado. Los botones seleccionados tienen papel marfil, tinta y marca de color. La composición y las decisiones visuales vigentes están en [Patrones y decisiones](REFERENCIAS.es.md).

![Vista previa con datos simulados](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/preview.webp)

## Pruebas sin abrir ventanas en el escritorio

Desde esta carpeta, `./preview.sh` ejecuta Qt Quick Test con salida offscreen (`tst_preview.qml`, `tst_surface.qml`, `tst_notices.qml`, `tst_tray.qml`, `tst_connectivity.qml`, `tst_displays.qml` y `tst_fixes.qml`) en un directorio temporal, sin dejar capturas en el árbol. Para regenerar las 76 capturas de la galería se usa `python3 tools/build_gallery.py` desde la raíz. `python3 -B test_shell.py` prueba el IPC de Quickshell, la carga de Live y la vista previa, y el cambio del indicador REC por archivo atómico. Usa un bus y rutas temporales. Los avisos de backends sin conexión son intencionales en esta segunda prueba. No usa las capas Wayland reales. Quickshell local fue compilado con Qt 6.12.0 y avisa de una posible incompatibilidad con el runtime 6.12.1.

## Sesión

El [supervisor](../sesion/README.es.md) suministra las rutas y el entorno de la sesión MNTG. `shell.qml` se lanza desde la sesión supervisada. El servidor de notificaciones y las acciones de conectividad pertenecen a MNTG; los controles actúan sobre el hardware real cuando la sesión está habilitada.

- Super+A y el grupo de estado alternan Control. Super+N muestra las notificaciones. Escape vuelve al nivel previo cuando el panel tiene foco. IPC `desktop` ofrece control, session, alerts, close, current, ready, rec y restartShell.
- Barra fija de 32 px con reloj centrado, espacios, indicador REC, estado y candado. Los espacios 1 a 5 permanecen disponibles aunque estén vacíos. Se añaden los demás espacios numerados activos según el ancho disponible. El reloj abre Actividad. Durante una grabación, REC muestra el tiempo transcurrido; también lo hacen el indicador flotante, el mosaico de Control y el botón de Gamebar. Sale de `started` en `mntg-recording.json`.
- Los avisos tienen una lista temporal sin persistencia y modo No molestar con excepciones por app. Pulsar el cuerpo de un aviso ejecuta su acción principal (en los de MNTG, abrir la captura o el vídeo); debajo caben hasta tres botones. En el centro, Enter o Espacio activan el cuerpo enfocado.
- Un aviso crítico atraviesa No molestar, no se cierra solo (se descarta con ×) y el siguiente no lo tapa. No aparece como emergente con la pantalla bloqueada ni con otro panel abierto.
- Al conectar o desconectar el cargador, un aviso inmediato indica el perfil activo y se corrige si el perfil cambia en los 10 s siguientes.
- Control permite activar radios, ajustar brillo y audio, silenciar salida y micrófono y consultar batería y perfil. Vigilia, bloqueo y grabación dependen de los servicios opcionales. El engranaje abre [Ajustes](#ajustes-de-mntg). Sesión reúne en columna bloquear, suspender, cerrar sesión, reiniciar y apagar, cada una con icono y nombre; `Ctrl+Alt+Supr` abre su panel directamente y cada acción actúa al primer clic.
- La primera barra usa la salida predeterminada. Siguen pendientes las barras por monitor, escala mixta, foco de capas, prueba de dispositivos y recuperación de servicios. El fondo de ondas solo está en Preview.qml.
- Las cinco fuentes de interfaz se incluyen en `assets/fonts` con sus licencias (Stack Sans e IBM Plex OFL; Phosphor MIT) y se cargan solo en el proceso de MNTG.

## Capas y foco

La barra y los IPC `desktop` y `drawers` comparten ScreenState. Las vistas disponibles son `control`, `clock` (Actividad), `alerts`, `toast` (aviso sin teclado), `overview`, `clipboard`, `emoji`, `appearance`, `gamebar` y `launcher`. La barra admite ocultarse; si se oculta durante una grabación, un indicador REC pequeño y pulsable (`RecPill`) muestra el tiempo transcurrido, se aparta a los 4 s y vuelve al llevar el puntero a la esquina inferior derecha. El resto de nombres reservados por drawers conservan estado para pruebas de exclusión, sin superficie ni contenido todavía.

Panels es común al laboratorio y a Preview. Escape cancela una confirmación, deselecciona el dispositivo, vuelve del detalle o cierra. La apertura recorre 8 px en 150 ms salvo movimiento reducido. El cierre libera el teclado inmediatamente. El bloqueo depende del estado publicado por energy.py. La detección de pantalla completa sigue el espacio normal o especial de la salida de la barra.

En TTY, abrir una aplicación con texto editable y comprobar que los huecos de la barra dejan pasar clics. Abrir Control, recorrerlo con Tab y Mayús+Tab, probar Escape por niveles y clic exterior. Verificar que vuelve la escritura a la aplicación y que un aviso breve no interrumpe el teclado. Repetir con pantalla completa, espacio especial y bloqueo. Confirmar que al regresar no reaparece ningún panel ni contraseña.

## Surface Engine

`SurfaceWindow.qml` agrupa barra, panel principal, selector inferior y OSD en una sola superficie transparente por pantalla (`Variants` sobre `Quickshell.screens`). La ventana cubre la salida sin reservar espacio adicional. La máscara limita la entrada a la barra y los controles. Las esquinas libres del monitor quedan rectas. `SurfaceFrame.qml` mantiene el perímetro en 0 px. Solo dibuja curvas interiores de hasta 12 px con el material de la superficie contigua. El marco se oculta al desactivar la barra, bloquear la sesión o usar pantalla completa en esa salida. Se conserva durante el autoocultado. `SurfaceReserve.qml` es la capa mínima separada de 1 px con `exclusiveZone: 32` para conservar la reserva estable y sin entrada. `SurfaceSensor.qml` es la capa de disparo de 2 px cuando la barra está oculta.

- **Registro y distribución** (`SurfaceEngine.qml`, `SurfaceLayout.js`): cada vista declara origen, tamaño deseado, mínimo, prioridad, progreso, entrada, reserva, foco y modelo. El solver calcula en coordenadas lógicas con anchos base 820/622/1120 (55/45)/620 y lateral 360–428. Si el lateral invade la zona central desplaza el grupo al área libre; si no cabe el mínimo suspende la vista anterior conservando su modelo. En solape vertical reduce primero la holgura desplazable hasta el mínimo protegido y solo entonces usa vistas alternas. Nunca deja dos vistas activas superpuestas.
- **Contacto** (`SurfaceMath.js`): mide `g` vertical y `w` de solape con las islas de la barra; une con `w >= 32` y `g <= 6`, separa solo al superar `g > 14`. Al unir lleva ambos bordes a la misma coordenada física y calcula hombros interiores de radio máximo 12 px acotado a media arista adyacente. Anchos iguales no generan hombros y nunca une salidas distintas.
- **Contorno y uniones**: franjas horizontales, unión de intervalos, perímetro por componente conexo y eliminación de aristas internas. `SurfaceSilhouette.qml` reutiliza las curvas de `SurfaceFrame.qml` en las uniones barra-panel, sin sombra desplazada; los controles internos no reciben curva. `SurfaceRegion.qml` aproxima la misma geometría con bandas interiores conservadoras desde píxeles físicos (48 bandas), excluyendo sombra, huecos y decoración.
- **Movimiento y foco**: apertura 240 ms con desplazamiento desde el borde, cierre 167 ms empezando por el progreso actual, movimiento reducido directo a la geometría final y sin temporizadores por fotograma en reposo. El foco se guarda como identificador (`search`) y se restaura sobre la vista vigente, no como referencia a una vista destruida. Durante el cierre se conserva el panel visible con `pageOverride` en `Panels.qml`.
- **Convivencia multipanel** (`SurfaceViews.js`, `ScreenState.qml`, `SurfaceSlot.qml`): el selector inferior (`clipboard`, `emoji`, `launcher`) y una vista superior acompañante (`control`, `alerts`, `clock`) pueden estar abiertos a la vez. `page` conserva la vista principal y `companion` la inferior; `closePage` cierra solo una capa y promueve la otra. Cada `SurfaceSlot` mantiene su modelo y su consulta aunque el motor suspenda temporalmente la geometría; el foco pertenece a la búsqueda cuando hay selector inferior, y el medidor de audio tiene un único dueño. El resto de vistas siguen siendo excluyentes. `drawers list`, `drawers closePage` y `drawers isOpen` reflejan el estado real.
- **Contacto visible** (`SurfaceContacts.qml`). Un acento blanco con filete oscuro señala el tramo de unión de la barra y el panel o de dos paneles apilados. Se calcula sobre el solape efectivo sin añadir regiones de entrada. Control y Actividad conservan su altura al compartir espacio con un selector desplazable.
- **OSD interactivo** (`Osd.qml`): aparece en el borde izquierdo, centrado verticalmente, al cambiar volumen, brillo o silencio, al pasar por el sensor lateral o con `drawers toggle osd`; apila icono dinámico, barra vertical con llenado desde abajo y porcentaje y usa `—` si el dato falta. El modo hover necesita permanecer 220 ms en el sensor, muestra volumen y brillo y permite arrastrar ambos sin colapsar a una sola métrica; se oculta al salir o tras 1,3 s sin actividad. El modo automático de una métrica también admite clic y arrastre, pausa la ocultación mientras se mantiene pulsado y se cierra tras 1,2–1,8 s si no se interactúa. El motor puede suspenderlo si no hay hueco.

`Preview.qml` usa el mismo `SurfaceEngine` y `SurfaceSilhouette` para posicionar los paneles, de modo que las capturas muestran la unión barra-panel y los hombros del motor. `surface.png` añade una demostración con Control + Portapapeles y OSD en la misma superficie.

`./preview.sh` ejecuta ahora `tst_preview.qml` y `tst_surface.qml`. El motor cubre en pruebas `g = 5/6/10/14/15`, `w = 31/32`, anchos invertidos, monitor retirado durante apertura, escalas 1/1.25/1.5/2, huecos con cero clics, sombra excluida, dos paneles con reparto vertical, texto privado limpio, reserva con barra oculta, multipanel con suspensión y foco de búsqueda, OSD sin entrada y sensores declarados de 2 px. **Pendiente en TTY/Wayland:** validar la carga real de `SurfaceWindow`/`SurfaceReserve`/`SurfaceSensor`, el paso de clics por la máscara, el foco exterior, la costura, la convivencia multipanel en pantalla real y el consumo. **Recordatorio:** la UI sigue teniendo una sola instancia visual principal por pantalla; el motor resuelve varias y conserva modelos suspendidos, pero el cableado actual cubre principal + selector inferior + OSD. El backend offscreen no carga `PanelWindow`.

### Validación en TTY · Surface Engine

En la sesión aislada, con `MNTG_SHELL` apuntando a la instancia de laboratorio:

```bash
qs ipc -p "$MNTG_SHELL" call drawers toggle clipboard
qs ipc -p "$MNTG_SHELL" call drawers toggle control
qs ipc -p "$MNTG_SHELL" call drawers list
qs ipc -p "$MNTG_SHELL" call drawers closePage control
qs ipc -p "$MNTG_SHELL" call drawers closePage clipboard
qs ipc -p "$MNTG_SHELL" call drawers toggle osd
qs ipc -p "$MNTG_SHELL" call drawers toggle bar   # ocultar y probar el sensor de 2 px
```

Comprobar: (1) Control y el selector inferior conviven si caben; en pantalla baja la vista superior puede suspenderse, pero la consulta del selector se conserva. (2) Escribir en el selector, pulsar o interactuar en Control y verificar que la consulta y el foco de búsqueda siguen; Escape cierra una sola capa. (3) La costura barra-panel no muestra doble sombra ni línea y los clics en huecos atraviesan. (4) El OSD se ve sobre el escritorio y sobre pantalla completa, no intercepta clic ni teclado y muestra `—` sin dato. (5) Ocultar la barra deja solo una franja sensible de 2 px arriba; un clic ahí la revela. (6) Repetir con escalas 1/1.25/1.5/2, monitor desconectado durante apertura, fullscreen, bloqueo y `--reduced-motion`; abrir/cerrar 30 veces y comparar memoria/CPU en reposo.

## Atmósfera y relieve

La revisión visual aplica los principios de relieve, atmósfera y foco a la identidad papel/tinta de MNTG:

- **Tokens** en `Ink.qml`: `paperLift` 3 / `paperLiftSmall` 2, `paperCantoWidth` 2, `focusRingWidth` 2 + `focusRingOffset` 2, `selectionBarWidth` 2, `rowDividerWidth` 1.5, radios 0/3/6/999, sombras duras `shadowInk`/`shadowInk2`, `accentHalo`, `rowDivider`, `hover` y duraciones por propósito 90/120/167/200/300 ms. `textureIntensity` admite `subtle` (0.18), `normal` (0.34) y `vivid` (0.52).
- **`Atmosphere.qml`**: lavado lineal + glows radiales amplios + canto inferior de 2 px; admite `seigaiha`, `grain` o `none`. Se pinta una vez por tamaño en Canvas, sin temporizadores por fotograma. `InkSurface` usa `none` por defecto: la trama Seigaiha queda como fondo sutil solo en Ajustes, Lanzador, Portapapeles y Emoji; la barra, Control, Actividad, Vista general, tarjetas y el resto de superficies usan fondo liso con relieve/glows. `Paper.qml` conserva su grano propio.
- **`InkSurface.qml`**: `Rectangle` con atmósfera detrás del contenido; lo usan Panels, Control, Actividad, Portapapeles/Emoji, Vista general, Apariencia, Gamebar/OSD, PinEditor, barra, Ajustes y Lanzador (Seigaiha sutil solo en Ajustes, Lanzador, Portapapeles y Emoji).
- **`FadeHairline.qml`**: filete horizontal degradado transparente → halo → centro → halo → transparente; se usa bajo la cabecera de Ajustes.
- **`Paper.qml` y `Tap.qml`**: papel con lavado cálido, grano y canto; botones con sombra dura de 3 px (2 px compactos), segunda capa en botones estándar, anillo de foco exterior 2+2 y marca de selección de 2 px. La barra de navegación y el lanzador usan la marca lateral de 2 px.
- MNTG conserva sus modos de apariencia Tinta, Grabado, Fijo, Vívido y Monocromo y sus tokens.

`./preview.sh`, `test_launcher_ui.py` y `test_settings_ui.py` ejecutan las pruebas offscreen; la galería se regenera con `tools/build_gallery.py`. **Pendiente en TTY/Wayland:** validar atmósfera, relieve, contraste de texto y rendimiento real.

## Vista general

![Simulación de la cuadrícula con dos salidas y cuatro espacios especiales](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/overview.webp)

Vista general abre directamente la cuadrícula sin cabecera. Tab cambia al siguiente monitor. La pestaña [Rendimiento](https://github.com/Brimx/MNTG/blob/gallery/screenshots/activity-performance.webp) se abre desde el reloj, en Actividad. Muestra carga, capacidad, tráfico por interfaz, batería y temperatura máxima. Al salir de la pestaña se descarga el monitor. Ajustes conserva los procesos y sensores detallados.

Super+Tab, el toque superior del touchpad y el botón + alternan la vista. El IPC es `qs ipc -p "$MNTG_SHELL" call overview toggle`. Se usa el mismo proceso de Quickshell. Funciona sobre el monitor enfocado. Cambiar de monitor activa su espacio actual.

- Los números 1 a 0 eligen el espacio de la decena actual. Flechas, HJKL y rueda navegan. Las filas vacías se ocultan salvo la fila activa. Enter y Escape cierran. La navegación cambia el espacio real.
- Clic sobre una ventana para enfocarla, central para solicitar cierre. Arrastrar entre espacios normales y especiales existentes. El movimiento comprueba identidad, dirección, monitor, espacio de origen y destino. Mayús + número mueve la ventana activa, además de los atajos Lua del escritorio.
- Las ventanas se obtienen de Hyprland. Las miniaturas usan ScreencopyView estático con el objeto Wayland de cada ventana. Se priorizan hasta 20 capturas visibles por historial de foco. El límite es de cantidad, no de bytes de GPU. Si el compositor no entrega una imagen se conserva la geometría con icono o inicial. Al cerrar o bloquear se descarga la vista. La simulación dibuja ejemplos locales sin capturar el escritorio.

### Validación en TTY

En el laboratorio, comprobar el toque superior ASCP1200, el cambio 10 → 11 → 20 y el cierre exterior. Probar una ventana desechable para el clic central. Comprobar la geometría con escalas distintas, una salida inactiva y un especial. Soltar sobre un especial y repetir retirando la ventana o desconectando la salida durante el gesto. Verificar bloqueo, fullscreen y retorno de foco. Medir memoria al abrir y cerrar 30 veces y comprobar que no se siguen capturando imágenes en reposo.

## Portapapeles y emojis

Ambos selectores aparecen centrados en el borde inferior. Ver vista previa y Ocultar vista previa alternan el detalle lateral sin perder la selección. El portapapeles empieza con el detalle abierto y los emojis con la cuadrícula completa. Cada panel recuerda su elección hasta reiniciar Quickshell.

**Super+V** abre el historial y **Super+.** abre emojis y símbolos. Super+Espacio conserva el cambio de teclado. Con el laboratorio iniciado, los destinos IPC son `drawers toggle clipboard` y `drawers toggle emoji`. El selector inferior puede convivir con Control, Actividad o Avisos como panel superior; se descarga al cerrar, bloquear o pasar a pantalla completa.

![Historial simulado](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/clipboard.webp)

![Emojis simulados](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/emoji.webp)

Escribir filtra con coincidencias difusas. En el portapapeles, ← y → recorren las secciones cuando el cursor está en el borde del texto; Ctrl+← y Ctrl+→ lo hacen siempre, también en emojis. Mayús+↑↓ o Ctrl+clic marcan varias entradas, Ctrl+A las marca todas, Supr pide confirmar y Enter las elimina. Las flechas cambian la selección. Enter, doble clic o Copiar colocan la entrada en la selección de Wayland. El pegado queda a cargo de la aplicación. Escape cancela una confirmación, limpia el filtro o cierra la vista. En emojis, Cargar más amplía el límite en lotes de 300. Se conservan hasta 24 recientes.

En el historial, Abrir requiere una acción explícita sobre un enlace HTTP(S) o una ruta local admitida. La vista de texto llega a 4000 caracteres. Las imágenes de hasta 4 MiB se entregan como datos embebidos sin crear miniaturas en disco. Eliminar y Vaciar historial requieren confirmación separada. Vaciar afecta también a entradas fuera del filtro. Pausar evita guardar nuevas entradas y conserva el historial existente. El máximo de filas limita lo mostrado, no la captura. Ver [almacenamiento y dependencias](../sesion/README.es.md#historial-y-catálogo-privados).

### Comprobación pendiente en Wayland

En TTY con el laboratorio aislado, verificar ambos atajos y la devolución de foco. Copiar y pegar texto, una imagen y un emoji compuesto entre dos aplicaciones de prueba. Usar una URL de prueba y una ruta temporal para Abrir. Confirmar que la pausa evita guardar nuevas entradas. Probar Escape en ambos diálogos, borrado de una entrada, vaciado de la base temporal y bloqueo con el panel visible. Medir latencia de tecla a dibujo y revisar glifos y escalas reales.

## Apariencia y fondos

![Selector con paisajes simulados](https://raw.githubusercontent.com/Brimx/MNTG/gallery/screenshots/appearance.webp)

La paleta del selector se calcula sobre una miniatura de hasta 320 px. La imagen aplicada mantiene su resolución original. El catálogo carga las imágenes visibles a demanda y el lanzador conserva hasta 24 previsualizaciones durante la consulta.

Desde Control → Ajustes → Apariencia o mediante `qs ipc -p "$MNTG_SHELL" call drawers toggle appearance` en el laboratorio. Se usa la carpeta de imágenes del usuario que inicia el supervisor, por defecto `~/Imágenes/Wallpapers`. Puede indicarse otra con `MNTG_WALLPAPERS`. Se admiten imágenes estáticas locales en subcarpetas sin enlaces simbólicos. El catálogo escribe miniaturas en `$XDG_CACHE_HOME/mntg/wallpapers`. Navegar y cambiar la paleta no escribe el fondo ni la configuración.

- Filtra por nombre y recorre el carrusel con flechas, Inicio y Fin. Espacio con el campo vacío o clic sobre la muestra amplía la imagen. Escape regresa de la ampliación o descarta el borrador.
- Elige Tinta, Grabado, Fijo, Vívido o Monocromo. Fijo conserva el esquema al recorrer otras imágenes. Pulsa una muestra de color para editar su valor hexadecimal. La flecha circular restablece ese rol y Restablecer quita los ajustes manuales.
- Enter o Usar fondo confirma la imagen y la paleta para todas las pantallas, con encuadre de cobertura. El shell solo actualiza el fondo y los colores tras recibir confirmación. Deshacer alterna con la revisión previa. Los originales deben permanecer disponibles y sin modificaciones. El primer Deshacer vuelve al estado inicial sin fondo personalizado.
- Se comprueba el contraste entre texto y fondo de la paleta (4,5:1) y entre foco y superficie (3:1). Un cambio simultáneo de revisión o contenido cancela la operación. Los archivos privados se restauran si falla la publicación o la recarga. El laboratorio usa rutas XDG efímeras. No se cambia la apariencia de otras aplicaciones.

### Verificación gráfica pendiente

En TTY, validar en Hyprland la capa de fondo sin entrada, el encuadre a distintas escalas, los bordes, la barra de grupo, la sombra y la devolución de foco. Comparar la paleta antes y después de Deshacer. Revisar entrada desde abajo y alternancia de detalle en ambos selectores. Medir memoria y CPU antes de plantear vídeo.

## Gamebar

[Vista simulada](https://github.com/Brimx/MNTG/blob/gallery/screenshots/gamebar.webp). Control incluye un acceso a Gamebar. Super+G abre o cierra la Gamebar en el monitor activo. Escape la cierra. El panel admite pantalla completa y se descarta al bloquear. Super+Alt+G conserva el salto al espacio 10.

- **Modo juego** guarda animaciones, desenfoque y sombras de esa instancia de Hyprland. Una segunda pulsación restaura esos valores. Abrir o cerrar la Gamebar conserva el modo.
- **Capturar** cierra el panel antes de copiar la pantalla activa al portapapeles. **Grabar** usa el servicio opcional de grabación con REC.
- El campo vacío edita el límite general. Escribe un ID y elige un límite para guardar una excepción. La cruz junto al campo vuelve al perfil general y conserva la excepción. Libre quita el límite. El valor se aplica al siguiente [inicio instrumentado](../sesion/README.es.md#juegos-en-el-laboratorio).
- MangoHud muestra los FPS dentro del juego y escribe logs privados en `$XDG_RUNTIME_DIR/mntg/mangohud` cuando se lanza con `gamebar.py run`. La Gamebar lee telemetría real (CSV de MangoHud o JSON en runtime con expiración de 5 s) para mostrar FPS actuales, frametime, promedio, 1 % bajo y mini gráfica; sin datos recientes vuelve a «—» sin estimar. Validar en Wayland el foco, la captura sin panel, REC y el contador con un título real.

## Escritorio y ventanas

El clic secundario en una zona libre del fondo abre el [menú del monitor](https://github.com/Brimx/MNTG/blob/gallery/screenshots/desktop-menu.webp). La ventana se coloca en coordenadas locales de la salida. Admite flechas, Inicio, Fin, Enter, Escape y cierre al perder el foco. Terminal y Thunar usan el escritorio XDG o el directorio personal del laboratorio. El fondo aleatorio se previsualiza antes de aplicar. Los fondos siguen siendo comunes a las salidas. Pantallas abre la página de consulta.

[Ventanas y reglas](https://github.com/Brimx/MNTG/blob/gallery/screenshots/desktop-windows.webp) permite previsualizar borde y esquinas, activar sombra y desenfoque y elegir qué grupos de ventanas nuevas van a sus espacios especiales. Restaurar prepara los valores iniciales. Aplicar guarda y recarga Hyprland. Si la recarga falla, se recupera la configuración previa.

En TTY, comprobar los cuatro extremos del fondo y un hueco entre mosaicos, con salida secundaria a la izquierda y escala mixta. Verificar clic secundario en aplicaciones, cierre exterior, bloqueo, pantalla completa, cambio de monitor, restauración de ventanas y apertura de Thunar.

## Actividad y audio

La pestaña [Clima](https://github.com/Brimx/MNTG/blob/gallery/screenshots/weather.webp) consulta la localidad elegida. Buscar envía el nombre y seleccionar un resultado activa la consulta por coordenadas. Desactivar conserva la localidad para volver a activarla. La vista usa las próximas 24 horas desde la hora de la lectura y siete días de máximas y mínimas. El puntero y las flechas recorren la gráfica. Las horas son locales al destino. El panel avisa si usa datos antiguos. No hay un servicio residente.

Pronóstico de [Open-Meteo](https://open-meteo.com/) y localidades de [GeoNames](https://www.geonames.org/), con valores redondeados y gráficas derivadas bajo [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Consultar los [términos de la API](https://open-meteo.com/en/terms) antes de distribuir.

El reloj abre Música cuando hay reproductor y [Calendario](https://github.com/Brimx/MNTG/blob/gallery/screenshots/calendar.webp) en caso contrario. El calendario funciona sin red ni agenda. Las flechas avanzan por día o semana, Inicio y Fin van al lunes y domingo, Re Pág y Av Pág cambian el mes y Mayús con esas teclas cambia el año. Hoy vuelve a la fecha local. El cambio de día conserva una selección diferente de hoy.

El reloj abre [Actividad](https://github.com/Brimx/MNTG/blob/gallery/screenshots/activity.webp). El transporte sigue visible en [Letras](https://github.com/Brimx/MNTG/blob/gallery/screenshots/lyrics.webp) y [Ecualizador](https://github.com/Brimx/MNTG/blob/gallery/screenshots/equalizer.webp). Con MPRIS compatible se puede desplazar la reproducción desde la pista o una línea sincronizada. El medidor indica picos de la salida y puede incluir otras aplicaciones.

El [mezclador](https://github.com/Brimx/MNTG/blob/gallery/screenshots/mixer.webp) permite cambiar dispositivos, balance, mono, volumen y destino por flujo. Para retirar el filtro, desactiva mono y aplica las bandas planas. Si cambia la salida mientras editas, comprueba el destino antes de volver a aplicar. Queda pendiente validar rutas y sonido con hardware.

Los títulos principales y los nombres de los controles rápidos usan Stack Sans Notch. La fuente monoespaciada preferida es JetBrainsMono Nerd Font Mono. Si no está disponible se usa IBM Plex Mono.

## Lanzador 06

[Vista simulada](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher.webp) · [Organización de fijados](https://github.com/Brimx/MNTG/blob/gallery/screenshots/pins.webp) · [Carrusel](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-walls.webp)

Al soltar Super izquierdo, Hyprland envía `drawers toggle launcher`. El selector inferior de tipo `apps` usa SurfaceWindow y puede convivir con Control. Escribe para buscar por nombre, alias, palabra clave o categoría. Ctrl+Tab alterna Recientes y A–Z. Flechas y Enter seleccionan y abren. Escape retrocede por niveles.

- Con la búsqueda vacía, ← y → recorren los fijados; ↑ desde la primera fila entra en ellos y ↓ vuelve a la lista. Enter abre el fijado o la carpeta.
- Clic secundario, Ctrl+Enter, Mayús+F10 o la tecla Menú muestra apertura, espacios numerados y especiales, seguimiento, acciones del escritorio, fijados, ubicaciones y recientes. Mostrar ubicación abre la carpeta en Thunar, con xdg-open como alternativa. La ruta también se puede copiar. El ejecutable ambiguo muestra el motivo.
- El lápiz edita un borrador de fijados con carpetas de un nivel, arrastre, teclado y deshacer. El engranaje cambia pestaña inicial, historial y filas. Las preferencias y hasta 30 ID recientes viven en XDG privado. El laboratorio temporal descarta estos datos al salir.
- Escribe `>` para ver los comandos en inglés. Las acciones se resuelven en el lanzador. Puedes agregar texto para filtrar y pulsar Esc para volver.
- [`> wallpaper`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-walls.webp) o `> wall` muestra una fila horizontal de fondos. [`> theme`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-theme.webp) muestra las cinco variantes del fondo aplicado. Si aún no hay fondo, Enter abre la galería. Usa ← y →, rueda o clic para previsualizar. Solo Enter guarda. Esc o cerrar cancela la vista previa.
- [`> power`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-power.webp) muestra los perfiles de energía en una fila. Usa ← y → y confirma con Enter. El sistema recibe una solicitud mediante Power Profiles Daemon. El lanzador comprueba el resultado en el Vivobook y señala componentes sin confirmar. La política de energía se consulta en `sesion/adapters/power_status.py`. [`> audio`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-audio.webp) muestra el volumen y el silencio de cada salida y micrófono. Elige con ↑ y ↓ y pulsa Enter para activar el perfil o cambiar el dispositivo predeterminado.
- [`> monitors`](https://github.com/Brimx/MNTG/blob/gallery/screenshots/launcher-monitors.webp) consulta las pantallas activas, resolución, frecuencia, escala y posición. Enter actualiza los datos.
- El catálogo se lee al abrir. Quedan pendientes la actualización en caliente mientras permanece abierto, la detección fiable de instancias únicas y comprobar la apertura en Wayland con Steam, Flatpak, terminal, escalas y combinaciones de Super. No se mueven ventanas según su título.

Desde quickshell, `python3 -B test_launcher_ui.py` ejecuta el lanzador y el editor offscreen además de las pruebas generales de `./preview.sh`. `python3 -B test_shell.py` valida la lectura de un catálogo temporal por IPC. El modo de prueba simula aperturas y ubicaciones.

## Ajustes de MNTG

Super+I y el engranaje de Control abren la misma ventana. Los detalles de Wi-Fi, Bluetooth, batería, audio y pantalla tienen un acceso directo a su página. El IPC de MNTG ofrece `desktop settings` y `desktop settingsPage`. En el laboratorio se guarda el tamaño en `$XDG_CONFIG_HOME/mntg/settings-window.json`. Al bloquear se cierra la ventana y se descartan los borradores sin aplicar.

Las páginas comparten una columna centrada (hasta 900 unidades; 1280 en
Apariencia, Pantallas, Rendimiento y Almacenamiento) con secciones tituladas.
Los atajos van uno por fila, agrupados por categoría.

Ctrl+F busca por opción o sinónimo. Flechas y Enter abren el resultado. Volver y Alt+← regresan desde los detalles y recorren el historial de secciones en la ventana amplia. Escape vuelve o cierra. Al reducir el ancho por debajo de 860 unidades lógicas se alternan índice y página. La ventana inicia en 960 × 660 si hay espacio. Las preferencias de la interfaz pertenecen al entorno privado de MNTG.

| Grupo | Página | Alcance de esta versión |
|---|---|---|
| Personal | [Apariencia](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-appearance.webp) | Galería, modos de color, edición de paleta, aplicar y deshacer. Movimiento reducido de sesión e [intensidad de textura](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-texture.webp) persistente. |
| | [Paneles](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-panels.webp) | Visibilidad de barra, auto-ocultado con umbral superior (`4/6/10/16 px`), barra unificada o en islas compatible con Surface Engine, densidad, historial, preferencias y editor de fijados del lanzador. |
| | [Notificaciones](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-notifications.webp) | No molestar temporal o indefinido, duración de avisos y apps que pueden saltarse No molestar (entre las que ya han avisado). Los avisos [críticos](https://github.com/Brimx/MNTG/blob/gallery/screenshots/notices-critical.webp) lo atraviesan siempre y su [emergente](https://github.com/Brimx/MNTG/blob/gallery/screenshots/notices-critical-toast.webp) no caduca. Todo persiste en `shell.json`; el temporizado respeta su hora de fin al reiniciar la shell. Con la pantalla bloqueada no se muestra nada. [Centro agrupado](https://github.com/Brimx/MNTG/blob/gallery/screenshots/notices.webp) con historial en memoria (100/25 por app), acciones y [bandeja plegable](https://github.com/Brimx/MNTG/blob/gallery/screenshots/tray.webp) en la barra. |
| | Atajos y gestos | [Gestos](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-gestures.webp) muestra cinco zonas del touchpad ASCP1200 y los gestos configurados en Hyprland. Seleccionar una zona explica su función sin ejecutarla. Teclado mantiene la consulta filtrable. Se personalizan, por captura o escritura y con [detección de conflictos](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-shortcut-conflict.webp): Ajustes, Proyectar, portapapeles, emojis, Control, F12, Super+Shift+S (si hay `hyprpicker`), Super+Shift+Alt+S, Super+Alt+O, Super+Shift+C y Super+Tab. Cada uno se restaura por separado y **Restaurar todo** pide confirmación. Una tecla F sola solo puede sustituir a otra tecla F. Las combinaciones originales se reservan para restaurarlas. |
| | [Capturas](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-captures.webp) | Carpetas de capturas y grabaciones (escritas o con **Elegir…**), guardar o solo copiar, aviso y edición automática con swappy. Se guardan en `capture.json`; `MNTG_SCREENSHOT_DIR` y `MNTG_RECORD_DIR` mandan. |
| | [Aplicaciones](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-apps-theme.webp) | Perfiles privados para Firefox (`userChrome.css`, `userContent.css`, `user.js`) y Thunar (overlay GTK 3/4, ajustes y fuentes privadas). Activar prepara los archivos; Quitar los borra. No toca GTK/Qt global, GSettings, MIME ni perfiles compartidos. |
| Equipo | [Pantallas](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-displays.webp) | Plano interactivo con arrastre/teclado, modo, escala nítida, giro, duplicado, perfiles y prueba reversible con cuenta atrás de 30 s. [Proyectar](https://github.com/Brimx/MNTG/blob/gallery/screenshots/control-project.webp) en Control con cuatro modos. |
| | [Red y VPN](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-connectivity.webp) | Wi-Fi, Ethernet, perfiles guardados y VPN con edición, activación y olvido confirmado sin exponer secretos; acceso a nmtui con Foot. |
| | Bluetooth | Radio, búsqueda manual, detalle de dispositivo (emparejar, confiar, alias, bloquear y olvidar con confirmación) y acceso a Audio. |
| | [Audio](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-audio.webp) | Mezclador de sesión. Puertos y perfiles mediante pwvucontrol. |
| | [Energía](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-energy.webp) | Estado, consulta de perfil, límite con aplicación directa y lectura de verificación, vigilia, bloqueo y suspensión si están disponibles (suspender se desactiva durante una grabación). |
| | [Teclado y RGB](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-keyboard.webp) | Color y brillo guardados. Arcoíris solo con proveedor compatible y acceso a la interfaz de control. |
| Sistema | [Apps e inicio](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-startup.webp) | Fijados, lanzador y arranque de auxiliares privados. Las entradas XDG externas se muestran en consulta. |
| | [Servicios](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-services.webp) | Iniciar y detener los cinco auxiliares privados disponibles: autorización (Polkit), multimedia Bluetooth (MPRIS), gestos, vigía de monitores (`monitor_watch.py`) e inhibidor por audio (`audio_inhibit.py`), evitando duplicados con unidades `systemd --user` ya activas. `keyd` y portales permanecen en consulta. |
| | Privacidad | Pausar nuevas copias sin leer el historial, vistas previas y estado de captura y bloqueo. |
| | Diagnóstico | Lectura puntual de memoria, versiones, batería y portal. Sin estimar FPS. |
| | [Rendimiento](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-performance.webp) | CPU, RAM, red, temperaturas, GPU, batería, raíz, actividad y procesos por memoria. Lectura directa de `/proc` y `/sys`; consulta automática tras 1 s de espera mientras la vista está visible, pausa común, selector de interfaz y gráficas de las últimas 60 lecturas de CPU, RAM y GPU. Los huecos indican pausas o datos ausentes. |
| | [Almacenamiento](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-storage.webp) | Selector de disco y partición, uso, espacio libre y disponible. [Montaje, desmontaje y expulsión](https://github.com/Brimx/MNTG/blob/gallery/screenshots/settings-storage-usb.webp) con confirmación y nueva comprobación de identidad. Eventos de UDisks y consulta de respaldo cada 30 s mientras se ve el panel. |

Desde quickshell, `python3 -B test_settings_ui.py` recorre las 18 páginas y prueba Control, borradores, teclado, bloqueo, métricas del sistema, perfiles privados de aplicaciones y vistas estrechas en Qt offscreen. Las capturas usan datos simulados. `python3 -B test_shell.py` prueba IPC con rutas temporales. La validación de foco y geometría en Wayland, dispositivos físicos y herramientas externas requiere el laboratorio gráfico.

# Barra y Control

[English](REFERENCIAS.md)

La revisión 05 fija la jerarquía. La 06 conserva este orden. El primer vistazo debe bastar para localizar estado, hora y bloqueo. Control concentra los ajustes frecuentes y devuelve al origen al cerrar.

- [GNOME Quick Settings](https://help.gnome.org/gnome-help/quick-settings.html.th) · flujo, lectura de la guía · se separan la acción de radio y la consulta de estado de cada conexión · se descarta la geometría de cápsulas. Dos conexiones, estados activo, apagado y ausente. Botón y detalle en Qt Quick, coste A.
- [W3C APG Slider](https://www.w3.org/WAI/ARIA/apg/patterns/slider/) · accesibilidad, lectura de la guía · flechas, Inicio, Fin y valor visible por teclado · se descarta la implementación ARIA de navegador. Dos carriles con porcentaje y estado no disponible. Slider de Qt Quick Controls, coste A.
- La trama de la vista previa es un fondo de prueba de Canvas que se dibuja una vez por tamaño. No forma parte del escritorio instalado.

## Revisión de jerarquía y papel

- [GNOME Quick Settings](https://help.gnome.org/gnome-help/quick-settings.html.th) · flujo, guía leída · dos radios, flecha independiente y lista por origen. Se conserva la acción directa y se descartan las cápsulas. Apagado, búsqueda, conectado, sin equipo y error. Botones y ListView virtualizada, coste A.
- [W3C APG Button](https://www.w3.org/WAI/ARIA/apg/patterns/button/) · accesibilidad, guía leída · estado persistente reconocible con teclado y nombre de acción. Se descarta depender del color y del marcado HTML. Una selección o varias activaciones, foco, reposo y pulsación. AbstractButton con inversión papel/tinta y marca, coste A. El grano del papel se dibuja una vez por tamaño en Canvas.

## Capas · revisión 06

- Teclado · [APG de W3C](https://www.w3.org/WAI/ARIA/apg/patterns/dialog-modal/), guía textual. A, comportamiento portable. Entrada por teclado, Tab y Escape desde confirmación, dispositivo, detalle y panel. El compositor recupera el teclado al desmontar la capa. Se descarta oscurecer el escritorio y capturar teclado para avisos breves.
- Entrada · [Region de Quickshell](https://quickshell.org/docs/v0.2.1/types/Quickshell/Region/), API textual y módulos locales de drawers. C, máscara de los tres grupos de la barra. Los huecos quedan libres. No requiere blobs ni una superficie de pantalla completa.
- Movimiento · [Caelestia 2.6](https://github.com/caelestia-dots/shell/releases/tag/v2.6.0), registro de cambios. B, conservar hover de Tap y foco de papel con borde azul. Entrada breve desde arriba, salida inmediata para soltar el teclado. Sin controles de bloqueo importados. Ink.motion en cero elimina el recorrido.
- Escala y prueba · cero o una capa interactiva, una lista virtualizada para 0/1/10/5000 avisos, altura acotada. Probar estados, interrupciones y navegación en Qt, cambiar entre IPC y barra. Verificar máscara y devolución real de foco en TTY.

## Vista general · revisión 04

- A · [GNOME, mover entre espacios](https://help.gnome.org/gnome-help/shell-workspaces-movewindow.html), guía textual. Arrastre directo de ventana, destino resaltado y alternativa de teclado. Se descarta la tira lateral, la cuadrícula conserva la posición de cada número.
- A · [W3C APG Grid](https://www.w3.org/WAI/ARIA/apg/patterns/grid/), patrón de teclado. Un punto de entrada y flechas espaciales. No recorrer cada miniatura con Tab. La dirección 04 pide activar el espacio real al navegar.
- C · [ScreencopyView](https://quickshell.org/docs/v0.2.1/types/Quickshell.Wayland/ScreencopyView/), API textual. Captura estática al abrir o cambiar ventanas. Se descarta el vídeo permanente. Geometría e icono si falta la captura.
- Escala · 0 ventanas conserva la fila activa, 1 respeta la geometría, 10 espacios por bloque, colecciones grandes limitan las capturas. Tinta para el lienzo, papel para el encabezado y sello para el espacio activo. Probar decenas, desaparición, arrastre y bloqueo.

## Portapapeles y símbolos

- A · [W3C Combobox](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/), guía textual. Mantener el foco en el filtro al navegar, Enter copia y Escape retrocede. Descartar el autocompletado que sustituye la consulta. En emoji usar navegación espacial.
- B · [GNOME Dialogs](https://developer.gnome.org/hig/patterns/feedback/dialogs.html), guía textual. Cancelación explícita y confirmación identificada para cada borrado irreversible. Sin aceptar la acción destructiva al pulsar Enter en la búsqueda.
- C · Composición propia. Cabecera de papel, lista o cuadrícula, detalle lateral y filtro inferior. Azul para selección y sello para riesgo. Vacío, una entrada, diez y miles con vistas virtualizadas. Verificar categorías, caracteres compuestos, errores, limpieza al cerrar y cambios rápidos entre paneles.

## Apariencia y fondos

- A · [W3C Listbox](https://www.w3.org/WAI/ARIA/apg/patterns/listbox/), guía de teclado. Flechas, Inicio y Fin recorren la tira de fondos. Se descarta aplicar al cambiar de selección. Enter confirma el borrador y Escape lo descarta.
- C · [Qt Quick Image](https://doc.qt.io/qt-6/qml-qtquick-image.html), API textual. Miniaturas asíncronas con tamaño acotado, retención de la imagen aplicada durante la carga. Sin decodificar originales en cada celda ni vídeo en reposo.
- B · Dirección 04. Papel en cabecera, muestra del escritorio y paleta editable por rol, carrusel y filtro inferior. Comprobar catálogo vacío, una y varias imágenes, listas virtualizadas, cambio rápido, contraste y reversión.

## Actividad y mezclador

- A · [W3C, pestañas](https://www.w3.org/WAI/ARIA/apg/patterns/tabs/), guía de teclado. Las flechas cambian el foco y Enter o Espacio abre la sección. Se descarta solicitar datos de cada pestaña al atravesarla. El transporte permanece en su sitio.
- B · [W3C, deslizadores](https://www.w3.org/WAI/ARIA/apg/patterns/slider/), guía de interacción. Flechas, inicio y fin, marcas, tiempos en Notch y valores de ganancia en dB. Sin escrituras mientras se arrastra el control.
- C · MNTG Dirección 04 y 06. Tinta, papel, sello, acento y nivel de salida real. Sin micrófono para el medidor. Cero o un reproductor y varios flujos, lista virtualizada. Verificar transporte sin letra, pausa, cierre, cambios de reproductor y rutas.

## Gamebar

- [Xbox Game Bar, guía de teclado](https://support.microsoft.com/en-us/accessibility/windows/use-a-screen-reader-to-record-your-screen-with-xbox-game-bar) · Acceso directo a captura y grabación juntas, con estado de parada explícito. Se descartan las combinaciones de Windows para conservar los atajos del laboratorio. Botones Tap con foco de teclado, coste A.
- Decisión de superficies · Una banda compacta de acciones y otra de límites. Se descarta la cuadrícula de widgets. El papel señala el estado activo y la cifra medida se separa del límite configurado.

## Lanzador 06

- [GNOME, abrir aplicaciones](https://help.gnome.org/gnome-help/shell-apps-open.html) · Flujo · escribir desde el primer instante y abrir el resultado con Enter. Se descarta usar una vista general como paso previo. Búsqueda local sobre el catálogo de apertura, coste A.
- [W3C APG, combobox](https://www.w3.org/WAI/ARIA/apg/patterns/combobox/) · Teclado · mantener el foco de edición y cambiar la selección con flechas. Se descarta el desplegable flotante. Las listas de Recientes y A–Z conservan su posición mientras se busca. TextField y ListView, coste A.
- Dirección 06 · Composición · franja de iconos reales, mosaicos de carpeta, títulos e información secundaria alineada a la derecha. La búsqueda ocupa el pie de papel. Se evita repetir nombres bajo cada fijado.

## Ajustes

- [GNOME HIG, barras laterales](https://developer.gnome.org/hig/patterns/nav/sidebars.html) · Navegación · controles de índice encima de la lista y selección reconocible. Se descarta la reordenación por uso porque las 14 rutas del ASCII conservan su posición por grupo. ListView con categorías, coste A.
- [GNOME HIG, búsqueda](https://developer.gnome.org/hig/patterns/nav/search.html) · Búsqueda · filtrado al escribir y acceso con teclado. Se descarta capturar texto globalmente para respetar los campos de contraseña, filtro y color. TextField, Ctrl+F y términos locales, coste A.
- Dirección 04 y revisión 06 · Composición · cabecera de papel, índice Personal, Equipo y Sistema, subpáginas de Paneles, mismos editores y servicios que los selectores y Control.

## Reloj, almacenamiento, escritorio y ajustes interactivos

- **Clima.** [Open-Meteo](https://open-meteo.com/en/docs) separa la observación, las horas y los días. Se alinean temperatura y precipitación por hora local. De [Tiempo de Apple](https://support.apple.com/es-es/105038) se conserva el horizonte de varios días, limitado a los siete que entrega el adaptador. Se omiten mapas y localización automática. La curva se repinta cuando cambia la serie.
- **Discos.** [GNOME Disks](https://apps.gnome.org/DiskUtility/) orienta la jerarquía de unidad y volúmenes. Un selector ocupa el lugar de una segunda barra lateral. La [guía de diálogos de GNOME](https://developer.gnome.org/hig/patterns/feedback/dialogs.html) orienta las confirmaciones con un verbo explícito y foco en Cancelar.
- **Escritorio.** [GNOME HIG](https://developer.gnome.org/hig/patterns/controls/menus.html) orienta la agrupación de acciones y [W3C APG](https://www.w3.org/WAI/ARIA/apg/patterns/menubar/) la navegación y el cierre. La edición de reglas ocupa el mismo panel para evitar submenús flotantes cerca del borde.
- **Entrada y textura.** La [guía de teclado de GNOME](https://developer.gnome.org/hig/guidelines/keyboard.html) orienta la captura y [Carbon](https://www.carbondesignsystem.com/building-blocks/core/components/slider/guidelines) el valor visible de brillo. Se permite introducir la combinación si el compositor la intercepta. La textura usa tres intensidades en vez de dar precisión artificial al nivel.
- **Servicios.** Se reservan [interruptores](https://developer.gnome.org/hig/patterns/controls/switches.html) para la preferencia de inicio. Los cambios de estado inmediato tienen botones y [respuesta visible junto a la acción](https://www.nngroup.com/articles/visibility-system-status/).

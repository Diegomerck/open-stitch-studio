import '../models/machine_preset.dart';
import '../models/stitch_object.dart';

/// Supported interface languages for Open Stitch Studio.
enum AppLanguage {
  es,
  en,
}

/// Lightweight, pure-Dart localization helper supporting Spanish (default) and
/// English UI copy without code generation or Flutter dependencies.
class AppStrings {
  const AppStrings(this.language);

  final AppLanguage language;

  bool get isEs => language == AppLanguage.es;

  static const AppStrings es = AppStrings(AppLanguage.es);
  static const AppStrings en = AppStrings(AppLanguage.en);

  static AppStrings forLanguage(AppLanguage lang) =>
      lang == AppLanguage.es ? es : en;

  // App bar & workflow step chips
  String get step1Chip => isEs ? '1. Importar' : '1. Import';
  String get step2Chip => isEs ? '2. Limpiar colores' : '2. Clean Colors';
  String get step3Chip => isEs ? '3. Generar puntadas' : '3. Generate Stitches';
  String get step4Chip =>
      isEs ? '4. Vista previa y exportar' : '4. Preview & Export';
  String get settingsTab => isEs ? 'Configuración' : 'Settings';
  String get processing => isEs ? 'Procesando...' : 'Processing...';

  // Step headers
  String stepLabel(int n) => isEs ? 'PASO $n' : 'STEP $n';
  String get step1Title => isEs ? 'Importar imagen' : 'Import Image';
  String get step2Title => isEs ? 'Limpiar colores' : 'Clean Colors';
  String get step3Title => isEs ? 'Generar puntadas' : 'Generate Stitches';
  String get step4Title => isEs ? 'Vista previa y exportar' : 'Preview & Export';

  // Home screen dialogs, empty states & snackbars
  String get selectImageDialogTitle =>
      isEs ? 'Seleccionar imagen PNG o JPG' : 'Select PNG or JPG image';
  String get exportPesDialogTitle => isEs
      ? 'Exportar archivo de bordado Brother .PES'
      : 'Export Brother .PES Embroidery File';
  String failedToLoadImage(Object e) =>
      isEs ? 'Error al cargar la imagen: $e' : 'Failed to load image: $e';
  String failedToGenerateSample(Object e) => isEs
      ? 'Error al generar el emblema de muestra: $e'
      : 'Failed to generate sample emblem: $e';
  String imageProcessingError(Object e) =>
      isEs ? 'Error al procesar la imagen: $e' : 'Image processing error: $e';
  String quantizationError(Object e) =>
      isEs ? 'Error de cuantización: $e' : 'Quantization error: $e';
  String stitchGenerationError(Object e) =>
      isEs ? 'Error al generar puntadas: $e' : 'Stitch generation error: $e';
  String exportedFileMessage(String name, int bytes) => isEs
      ? 'Exportado $name ($bytes bytes)'
      : 'Exported $name ($bytes bytes)';
  String exportFailed(Object e) =>
      isEs ? 'Error al exportar: $e' : 'Export failed: $e';
  String get importHeroTitle => isEs
      ? 'Importa una imagen para comenzar a digitalizar'
      : 'Import an image to start digitizing';
  String get importHeroSubtitle => isEs
      ? 'Procesamiento 100 % offline en Dart puro — PNG/JPG a Brother .PES'
      : '100% pure-Dart offline processing — PNG/JPG to Brother .PES';
  String get pickPngJpgShort => isEs ? 'Elegir PNG / JPG' : 'Pick PNG / JPG';
  String get trySampleEmblem =>
      isEs ? 'Probar emblema de muestra' : 'Try Sample Emblem';
  String get originalImage => isEs ? 'Imagen original' : 'Original Image';
  String quantizedImageTitle(int count) =>
      isEs ? 'Cuantizada ($count colores)' : 'Quantized ($count colors)';

  // Step 1 panel
  String get importDescription => isEs
      ? 'Selecciona una imagen PNG o JPG desde tu equipo para digitalizar sin conexión en Dart puro.'
      : 'Select a PNG or JPG image from disk to digitize offline using 100% pure Dart.';
  String get pickPngJpgImage =>
      isEs ? 'Elegir imagen PNG / JPG' : 'Pick PNG / JPG Image';
  String get loadBuiltInSample =>
      isEs ? 'Cargar muestra integrada' : 'Load Built-in Sample';
  String get loadedImage => isEs ? 'Imagen cargada' : 'Loaded Image';
  String get fileLabel => isEs ? 'Archivo' : 'File';
  String get dimensionsLabel => isEs ? 'Dimensiones' : 'Dimensions';

  // Step 2 panel
  String get solidColorCount =>
      isEs ? 'Cantidad de colores sólidos (N)' : 'Solid Color Count (N)';
  String get despeckleTitle =>
      isEs ? 'Eliminar motas (mayoría 3×3)' : 'Despeckle (3×3 Majority)';
  String get despeckleSubtitle => isEs
      ? 'Reduce ruido aislado de 1 píxel antes de trazar.'
      : 'Reduces isolated 1-pixel noise before tracing.';
  String get snapDarkestTitle =>
      isEs ? 'Ajustar más oscuro → #20 Negro' : 'Snap Darkest → #20 Black';
  String get snapDarkestSubtitle => isEs
      ? 'Fija los contornos oscuros a negro puro para mantener bordes nítidos.'
      : 'Pins dark outlines to true black so edges stay crisp.';
  String get outlineBoostTitle => isEs
      ? 'Reforzar contornos (cerrar huecos)'
      : 'Outline Boost (Close Gaps)';
  String get outlineBoostSubtitle => isEs
      ? 'Une huecos de 1–2 px en líneas oscuras para trazos continuos.'
      : 'Bridges 1–2 px gaps in dark linework into continuous contours.';
  String get quantizedPaletteHeader => isEs
      ? 'Paleta cuantizada → Hilos Brother'
      : 'Quantized Palette → Brother Threads';
  String get importFirstHint => isEs
      ? 'Importa una imagen primero para previsualizar los colores cuantizados.'
      : 'Import an image first to preview quantized colors.';
  String areaPercent(double pct) =>
      isEs ? '${pct.toStringAsFixed(1)}% área' : '${pct.toStringAsFixed(1)}% area';
  String get continueToStitches =>
      isEs ? 'Continuar a puntadas' : 'Continue to Stitches';

  // Step 3 panel & stitch types
  String get clickShapeTip => isEs
      ? 'Consejo: Haz clic en cualquier figura del lienzo para editarla o eliminarla (Supr).'
      : 'Tip: Click any shape on the canvas to edit or delete it (Del).';
  String get defaultStitchType =>
      isEs ? 'Tipo de puntada predeterminado' : 'Default Stitch Type';

  String fillTypeShort(StitchFillType t) => switch (t) {
        StitchFillType.tatamiFill => 'Tatami',
        StitchFillType.fillAndOutline => isEs ? 'Ambos' : 'Both',
        StitchFillType.satin => isEs ? 'Satín' : 'Satin',
        StitchFillType.runningStitch => isEs ? 'Pespunte' : 'Run',
      };

  String fillTypeLabel(StitchFillType t) => switch (t) {
        StitchFillType.tatamiFill => isEs ? 'Puntada Tatami' : 'Tatami',
        StitchFillType.fillAndOutline =>
          isEs ? 'Relleno + Contorno' : 'Fill + Outline',
        StitchFillType.satin => isEs ? 'Satín' : 'Satin',
        StitchFillType.runningStitch => isEs ? 'Pespunte' : 'Running',
      };

  String fillTypeTooltip(StitchFillType t) => switch (t) {
        StitchFillType.tatamiFill => isEs
            ? 'Puntada Tatami (Relleno): filas paralelas escalonadas para cubrir áreas grandes y sólidas.'
            : 'Tatami (Complex Fill): staggered parallel rows for large, solid fill areas.',
        StitchFillType.fillAndOutline => isEs
            ? 'Relleno + Contorno: aplica Puntada Tatami por dentro y un borde limpio de Pespunte alrededor.'
            : 'Fill + Outline: combines Tatami fill inside with a clean Running Stitch border.',
        StitchFillType.satin => isEs
            ? 'Satín (Plumetis / Zigzag): puntadas continuas en zigzag suaves para bordes, letras y trazos angostos.'
            : 'Satin (Column / Zig-Zag): smooth side-to-side zig-zag column for borders, lettering, and narrow shapes.',
        StitchFillType.runningStitch => isEs
            ? 'Pespunte (Puntada corrida / Corrido): línea sencilla continua sobre el contorno para detalles finos.'
            : 'Running Stitch (Run / Single Run): single continuous line following the outline for fine details.',
      };

  String fillTypeDescription(StitchFillType t) => switch (t) {
        StitchFillType.tatamiFill => isEs
            ? 'Líneas paralelas inclinadas de Puntada Tatami.'
            : 'Parallel angled Tatami scanlines.',
        StitchFillType.fillAndOutline => isEs
            ? 'Relleno Tatami más un contorno limpio de Pespunte.'
            : 'Tatami fill plus a clean perimeter running-stitch outline.',
        StitchFillType.satin => isEs
            ? 'Columna suave de Satín en zigzag perpendicular sobre contornos.'
            : 'Smooth perpendicular zig-zag Satin column along contours.',
        StitchFillType.runningStitch => isEs
            ? 'Borde de Pespunte subdividido uniformemente alrededor de cada región.'
            : 'Evenly subdivided running-stitch border around each region.',
      };

  String get autoDetectThinOutlinesTitle => isEs
      ? 'Autodetectar contornos oscuros finos'
      : 'Auto-detect Thin Dark Outlines';
  String get autoDetectThinOutlinesSubtitle => isEs
      ? 'Las capas oscuras reciben relleno Tatami continuo + contorno de pespunte.'
      : 'Dark outline layers get continuous Tatami fill + perimeter outline.';
  String get edgeRunUnderlayTitle => isEs
      ? 'Refuerzo de borde (0.4 mm interior)'
      : 'Edge-Run Underlay (0.4 mm inset)';
  String get edgeRunUnderlaySubtitle => isEs
      ? 'Cose un perímetro interior ligero antes del relleno Tatami para estabilizar la tela.'
      : 'Stitches a lightweight inset perimeter before Tatami fill to stabilize fabric.';
  String get centerWalkUnderlayTitle =>
      isEs ? 'Refuerzo central' : 'Center-Walk Underlay';
  String get centerWalkUnderlaySubtitle => isEs
      ? 'Recorre la línea central antes del zigzag de Satín para evitar fruncidos.'
      : 'Runs down the path centerline before Satin zig-zag to prevent puckering.';
  String get targetWidth => isEs ? 'Ancho objetivo' : 'Target Width';
  String get rowDensity => isEs ? 'Densidad de fila' : 'Row Density';
  String get satinWidth => isEs ? 'Ancho de Satín' : 'Satin Width';
  String get satinDensity => isEs ? 'Densidad de Satín' : 'Satin Density';
  String get maxStitchLength =>
      isEs ? 'Largo máx. de puntada' : 'Max Stitch Length';
  String get polygonSimplify =>
      isEs ? 'Simplificación de polígono' : 'Polygon Simplify';
  String get pullCompensation =>
      isEs ? 'Compensación de encogimiento' : 'Pull Compensation';
  String get minRegionSize =>
      isEs ? 'Tamaño mín. de región' : 'Min Region Size';
  String get generateStitchesButton =>
      isEs ? 'Generar puntadas' : 'Generate Stitches';
  String get layerControls => isEs ? 'Controles de capa' : 'Layer Controls';
  String get autoAngles => isEs ? 'Auto ángulos' : 'Auto Angles';
  String get hideLayer => isEs ? 'Ocultar capa' : 'Hide layer';
  String get showLayer => isEs ? 'Mostrar capa' : 'Show layer';
  String get thinToRunBadge => isEs ? 'Fino→Pesp.' : 'Thin→Run';
  String get widthShort => isEs ? 'Ancho' : 'Width';
  String get densityShort => 'Dens.';
  String get angleShort => isEs ? 'Ángulo' : 'Angle';

  // Step 4 panel & selected object card
  String get generateBeforeExportHint => isEs
      ? 'Genera puntadas en el Paso 3 antes de previsualizar y exportar.'
      : 'Generate stitches in Step 3 before previewing and exporting.';
  String get designLabelField =>
      isEs ? 'Etiqueta del diseño (LA:)' : 'Design Label (LA:)';
  String get designLabelHelper => isEs
      ? 'Hasta 16 caracteres ASCII incrustados en la cabecera PEC'
      : 'Up to 16 ASCII characters embedded in PEC header';
  String get designStatistics =>
      isEs ? 'Estadísticas del diseño' : 'Design Statistics';
  String get totalStitches =>
      isEs ? 'Total de puntadas' : 'Total Stitches';
  String get jumpsTrims =>
      isEs ? 'Puntadas de salto / cortes' : 'Jumps / Trims';
  String get activeColors => isEs ? 'Colores activos' : 'Active Colors';
  String get colorLayersHeader => isEs
      ? 'Capas de color (Vista previa y exportar)'
      : 'Color Layers (Preview & Export)';
  String get stitchesWord => isEs ? 'puntadas' : 'stitches';
  String get exportPesButton =>
      isEs ? 'Exportar .PES (#PES0001)' : 'Export .PES (#PES0001)';
  String get selectedObject =>
      isEs ? 'Objeto seleccionado' : 'Selected Object';
  String get selectedObjectsTitle =>
      isEs ? 'Objetos seleccionados' : 'Selected Objects';
  String selectedObjectsCount(int count) => isEs
      ? (count == 1 ? '1 elemento seleccionado' : '$count elementos seleccionados')
      : (count == 1 ? '1 selected element' : '$count selected elements');
  String deleteSelectedBatch(int count) => isEs
      ? 'Eliminar $count seleccionados'
      : 'Delete $count Selected';
  String get deleteSelectedBatchTooltip => isEs
      ? 'Excluye todos los elementos seleccionados de las puntadas, estadísticas y exportación .PES (tecla Supr / Retroceso).'
      : 'Excludes all selected elements from stitches, design statistics, and .PES export (Delete / Backspace key).';
  String get clearSelection => isEs ? 'Limpiar selección' : 'Clear Selection';
  String get objectVisible => isEs ? 'Objeto visible' : 'Object Visible';
  String get deleteExcludeObject =>
      isEs ? 'Eliminar / Excluir' : 'Delete / Exclude';
  String get deleteExcludeObjectTooltip => isEs
      ? 'Excluye este elemento de las puntadas, estadísticas y exportación .PES (tecla Supr / Retroceso).'
      : 'Excludes this element from stitches, design statistics, and .PES export (Delete / Backspace key).';
  String get restoreDeleted =>
      isEs ? 'Restaurar eliminados' : 'Restore Deleted';
  String get restoreDeletedTooltip => isEs
      ? 'Vuelve a incluir todos los elementos excluidos en el diseño.'
      : 'Re-includes all excluded elements in the design.';
  String excludedObjectsSummary(int count) => isEs
      ? (count == 1 ? '1 elemento excluido' : '$count elementos excluidos')
      : (count == 1 ? '1 excluded element' : '$count excluded elements');
  String get resetToLayerDefault =>
      isEs ? 'Restaurar valor de capa' : 'Reset to Layer Default';

  // Canvas
  String get noStitchesYet => isEs
      ? 'Aún no se han generado puntadas'
      : 'No stitches generated yet';
  String get completeStepsHint => isEs
      ? 'Completa los Pasos 1–3 para previsualizar las puntadas de bordado.'
      : 'Complete Steps 1–3 to preview embroidery stitches.';
  String get lightFabric => isEs ? 'Tela clara' : 'Light Fabric';
  String get darkStudio => isEs ? 'Estudio oscuro' : 'Dark Studio';
  String get grid => isEs ? 'Cuadrícula' : 'Grid';
  String get hoop => isEs ? 'Bastidor' : 'Hoop';
  String get jumps => isEs ? 'Saltos' : 'Jumps';
  String get outlines => isEs ? 'Contornos' : 'Outlines';
  String get drops => isEs ? 'Pinchazos' : 'Drops';
  String get zoomOut => isEs ? 'Alejar' : 'Zoom Out';
  String get fitView => isEs ? 'Ajustar vista' : 'Fit View';
  String get zoomIn => isEs ? 'Acercar' : 'Zoom In';
  String hoopDimensionsLabel(int w, int h) =>
      isEs ? 'Bastidor $w×$h mm' : '$w×$h mm hoop';

  // Settings screen
  String get settingsTitle => isEs ? 'Configuración' : 'Settings';
  String get settingsSubtitle => isEs
      ? 'Personaliza el idioma, la apariencia y tu máquina de bordar.'
      : 'Customize language, appearance, and your embroidery machine.';
  String get backToEditor => isEs ? 'Volver al editor' : 'Back to Editor';
  String get languageTitle => isEs ? 'Idioma' : 'Language';
  String get languageSubtitle => isEs
      ? 'Cambia el idioma de la interfaz de inmediato.'
      : 'Switch the interface language immediately.';
  String get languageSpanish => 'Español';
  String get languageEnglish => 'English';
  String get appearanceTitle => isEs ? 'Apariencia' : 'Appearance';
  String get appearanceSubtitle => isEs
      ? 'Elige entre modo oscuro de alto contraste o modo claro.'
      : 'Choose between high-contrast dark mode or clean light mode.';
  String get themeDark => isEs ? 'Oscuro' : 'Dark';
  String get themeLight => isEs ? 'Claro' : 'Light';
  String get settingsSavedNote => isEs
      ? 'Las preferencias se guardan localmente en este dispositivo.'
      : 'Preferences are saved locally on this device.';

  // Machine presets & hoop overflow
  String get machinePresetTitle =>
      isEs ? 'Máquina de bordar' : 'Embroidery Machine';
  String get machinePresetSubtitle => isEs
      ? 'Configura automáticamente el bastidor, formato y límites de puntada.'
      : 'Automatically configures hoop bounds, export format, and stitch limits.';
  String get machineLabel => isEs ? 'Máquina' : 'Machine';
  String get customMachineName =>
      isEs ? 'Personalizada / Genérica' : 'Custom / Generic';
  String machinePresetDisplayName(MachinePreset p) =>
      p.isCustom && p.id == MachinePresets.customId
          ? customMachineName
          : p.name;
  String get hoopSizeLabel => isEs ? 'Bastidor' : 'Hoop';
  String get hoopWidthLabel =>
      isEs ? 'Ancho del bastidor' : 'Hoop Width';
  String get hoopHeightLabel =>
      isEs ? 'Alto del bastidor' : 'Hoop Height';
  String get exportFormatLabel => isEs ? 'Formato' : 'Format';
  String get paletteLabel => isEs ? 'Paleta' : 'Palette';
  String get maxStitchLimitLabel => isEs ? 'Puntada máx.' : 'Max Stitch';
  String get hoopOverflowTitle =>
      isEs ? 'Excede el bastidor' : 'Exceeds Hoop Bounds';
  String hoopOverflowDetail(
    String machineName,
    double designW,
    double designH,
    double hoopW,
    double hoopH,
  ) =>
      isEs
          ? 'El diseño (${designW.toStringAsFixed(1)} × ${designH.toStringAsFixed(1)} mm) supera el bastidor de $machineName (${hoopW.toInt()} × ${hoopH.toInt()} mm). Reduce el ancho objetivo o cambia de máquina.'
          : 'Design (${designW.toStringAsFixed(1)} × ${designH.toStringAsFixed(1)} mm) exceeds $machineName hoop (${hoopW.toInt()} × ${hoopH.toInt()} mm). Reduce Target Width or switch machines.';

  // Top bar theme toggle tooltips
  String get switchToLightMode =>
      isEs ? 'Cambiar a modo claro' : 'Switch to Light Mode';
  String get switchToDarkMode =>
      isEs ? 'Cambiar a modo oscuro' : 'Switch to Dark Mode';

  // Beginner-friendly hover tooltips (Wilcom-style terminology)
  String get solidColorCountTooltip => isEs
      ? 'Reduce la imagen a este número de colores sólidos de hilo para mapearlos a la paleta Brother.'
      : 'Reduces the image to this number of solid thread colors mapped to the Brother palette.';
  String get despeckleTooltip => isEs
      ? 'Eliminar motas: limpia píxeles sueltos de ruido sin borrar líneas oscuras finas.'
      : 'Despeckle: cleans isolated 1-pixel noise specks without erasing thin dark linework.';
  String get snapDarkestTooltip => isEs
      ? 'Fija los trazos más oscuros a #20 Negro para que los contornos no se conviertan en café oscuro.'
      : 'Pins the darkest outlines to #20 Black so linework does not turn into dark brown.';
  String get outlineBoostTooltip => isEs
      ? 'Cierra huecos de 1–2 px en líneas negras rotas (cierre morfológico) sin engrosar el contorno.'
      : 'Bridges 1–2 px breaks in thin black lines (morphological closing) without bloating stroke width.';
  String get autoDetectThinOutlinesTooltip => isEs
      ? 'Detecta capas oscuras y combina relleno Tatami continuo con borde de Pespunte para no perder detalles.'
      : 'Detects dark layers and combines continuous Tatami fill with a Running Stitch border to preserve details.';
  String get edgeRunUnderlayTooltip => isEs
      ? 'Refuerzo de borde (Underlay / Base): puntada previa interior que fija la tela al estabilizador antes del relleno.'
      : 'Edge-Run Underlay: inset foundation stitch sewn before Tatami fill to stabilize fabric.';
  String get centerWalkUnderlayTooltip => isEs
      ? 'Refuerzo central (Center-Walk Underlay): pespunte por el centro del trazo antes del Satín para evitar fruncidos.'
      : 'Center-Walk Underlay: centerline foundation run before Satin zig-zag to prevent fabric puckering.';
  String get rowDensityTooltip => isEs
      ? 'Espaciado / Densidad de fila: distancia entre líneas de puntadas. Menor valor (0.35–0.40 mm) = relleno más tupido.'
      : 'Spacing / Density: distance between stitch rows. Smaller values (0.35–0.40 mm) give denser coverage.';
  String get satinWidthTooltip => isEs
      ? 'Ancho de Satín (Plumetis): grosor en milímetros de la columna en zigzag.'
      : 'Satin Column Width: thickness of the zig-zag column in millimeters.';
  String get satinDensityTooltip => isEs
      ? 'Espaciado / Densidad de Satín: distancia entre puntadas del zigzag (0.35 mm recomendado).'
      : 'Satin Spacing / Density: distance between zig-zag rows (0.35 mm recommended).';
  String get maxStitchLengthTooltip => isEs
      ? 'Largo máximo antes de dividir un trazo largo en varias puntadas para evitar hilos flojos.'
      : 'Maximum length before splitting long segments into multiple stitches to avoid loose threads.';
  String get polygonSimplifyTooltip => isEs
      ? 'Suaviza los escalones de píxeles en bordes rectos conservando las esquinas afiladas (en Vector suave se mantiene ultraligera ≤ 0.25 px).'
      : 'Smooths pixel stair-steps along straight edges while keeping sharp corners pointy (kept ultra-light ≤ 0.25 px in Smooth Vector mode).';
  String get pullCompensationTooltip => isEs
      ? 'Compensación de tire (encogimiento): ensancha ligeramente los rellenos (0.20–0.30 mm) para evitar huecos por tensión del hilo.'
      : 'Pull Compensation: slightly expands fills (0.20–0.30 mm) to prevent gaps caused by thread pull.';
  String get minRegionSizeTooltip => isEs
      ? 'Filtra motas muy pequeñas; los detalles oscuros (≥ 6 px, como narices o puntos) siempre se conservan.'
      : 'Filters tiny noise specks; dark details (≥ 6 px, like noses and dots) are always preserved.';
  String get jumpsTrimsTooltip => isEs
      ? 'Salto / Corte (Jump / Trim): desplazamientos sin coser entre zonas separadas donde la máquina salta o corta el hilo.'
      : 'Jump / Trim: non-stitching travel moves between separated shapes where the machine jumps or trims thread.';

  // Exact physical sizing & hoop positioning
  String get sizingAndPositionTitle =>
      isEs ? 'Tamaño y posición en bastidor' : 'Size & Hoop Position';
  String get widthMmLabel => isEs ? 'Ancho (mm)' : 'Width (mm)';
  String get heightMmLabel => isEs ? 'Alto (mm)' : 'Height (mm)';
  String get lockAspectRatioTooltip => isEs
      ? 'Bloquear proporción (mantiene ancho y alto proporcionales)'
      : 'Lock Aspect Ratio (keep width and height proportional)';
  String get unlockAspectRatioTooltip => isEs
      ? 'Proporción desbloqueada (permite ajustar ancho y alto por separado)'
      : 'Aspect Ratio Unlocked (adjust width and height independently)';
  String get rotationLabel => isEs ? 'Rotación' : 'Rotation';
  String get rotationTooltip => isEs
      ? 'Gira el diseño dentro del bastidor en grados (0°–360°).'
      : 'Rotates the design inside the hoop in degrees (0°–360°).';
  String get hoopPositionLabel =>
      isEs ? 'Posición en bastidor' : 'Hoop Offset';
  String get centerInHoop =>
      isEs ? 'Centrar en bastidor' : 'Center in Hoop';
  String get centerInHoopTooltip => isEs
      ? 'Centra el diseño en el origen (0, 0 mm) del bastidor activo.'
      : 'Centers the design at (0, 0 mm) inside the active hoop.';
  String get moveDesignChip => isEs ? 'Mover' : 'Move';
  String get moveDesignTooltip => isEs
      ? 'Arrastra sobre el lienzo para mover el diseño dentro del bastidor.'
      : 'Drag on the canvas to move the design inside the hoop.';
  String get boxSelectChip =>
      isEs ? 'Selección por área' : 'Box Select';
  String get boxSelectTooltip => isEs
      ? 'Arrastra un rectángulo sobre el lienzo para seleccionar varios elementos a la vez y eliminarlos con un clic o con Supr.'
      : 'Drag a rectangle on the canvas to select multiple elements at once and delete them with one click or Delete.';
  String get eraserChip => isEs ? 'Borrador' : 'Eraser';
  String get eraserTooltip => isEs
      ? 'Haz clic o desliza el pincel sobre elementos no deseados (como marcas de agua) para excluirlos al instante.'
      : 'Click or drag the brush over unwanted elements (such as watermarks) to exclude them immediately.';

  // Tracing mode selector (vtracer WASM / smooth fallback vs pixel classic)
  String get tracingModeTitle => isEs ? 'Modo de trazado' : 'Tracing Mode';
  String get tracingModeTooltip => isEs
      ? 'Elige cómo convertir los colores en trazos vectoriales: Vector suave usa vtracer con curvas Bézier limpias; Píxel clásico usa contornos poligonales directos.'
      : 'Choose how color regions are traced into vectors: Smooth Vector uses vtracer with clean Bezier curves; Pixel Classic uses direct pixel-contour polygons.';
  String get tracingModeSmoothLabel =>
      isEs ? 'Vector suave' : 'Smooth Vector';
  String get tracingModeSmoothTooltip => isEs
      ? 'Vector suave (vtracer): ajusta curvas Bézier suaves y recortadas sin solapamientos para bordes limpios, conservando esquinas afiladas y detalles pequeños.'
      : 'Smooth Vector (vtracer): fits smooth non-overlapping cutout Bezier curves for crisp outlines while preserving sharp corners and tiny details.';
  String get tracingModeClassicLabel =>
      isEs ? 'Píxel clásico' : 'Pixel Classic';
  String get tracingModeClassicTooltip => isEs
      ? 'Píxel clásico: traza contornos directos por píxel con simplificación RDP y suavizado de esquinas en Dart puro.'
      : 'Pixel Classic: traces direct pixel boundaries with RDP simplification and corner-preserving smoothing in pure Dart.';
  String tracingModeSmoothDesc(bool wasmActive) => isEs
      ? (wasmActive
          ? 'Curvas Bézier suaves sin solapamientos con vtracer (WASM activo).'
          : 'Curvas Bézier suaves (respaldo de alto detalle en Dart puro).')
      : (wasmActive
          ? 'Non-overlapping smooth Bezier cutouts via vtracer (WASM active).'
          : 'Smooth Bezier curves (high-fidelity pure-Dart fallback).');
  String get tracingModeClassicDesc => isEs
      ? 'Contornos clásicos por píxel con simplificación RDP en Dart puro.'
      : 'Classic pixel-contour tracing with RDP simplification in pure Dart.';

  // =========================================================================
  // Docked Wilcom/Inkscape Studio UI (Phase 3)
  // =========================================================================

  // Top Menu / Mode Bar
  String get studioTitle => 'Open Stitch Studio';
  String get workspaceModeVector => 'Vector';
  String get workspaceModeStitch => isEs ? 'Bordado' : 'Stitch';
  String get workspaceModeVectorTooltip => isEs
      ? 'Modo Vector: edita contornos, nodos, limpieza y trazado vtracer sin perder puntadas.'
      : 'Vector mode: edit outlines, nodes, cleanup, and vtracer tracing without losing stitches.';
  String get workspaceModeStitchTooltip => isEs
      ? 'Modo Bordado: configura tipos de puntada, ángulo, densidad, refuerzos y secuencia.'
      : 'Stitch mode: configure stitch types, angles, density, underlay, and sew-out sequence.';
  String get importPngSvg => isEs ? 'Importar PNG/SVG' : 'Import PNG/SVG';
  String get importPngSvgTooltip => isEs
      ? 'Importa una imagen PNG/JPG para auto-trazar con vtracer 1.0 o un archivo vectorial SVG.'
      : 'Import a PNG/JPG image to auto-trace with vtracer 1.0 or a vector SVG file.';
  String get loadSampleShort => isEs ? 'Muestra' : 'Sample';
  String get loadSampleTooltip => isEs
      ? 'Carga el emblema de muestra integrado para probar el motor de bordado Rust al instante.'
      : 'Loads the built-in sample emblem to test the Rust embroidery engine right away.';
  String get undoTooltip =>
      isEs ? 'Deshacer (Ctrl+Z)' : 'Undo (Ctrl+Z)';
  String get redoTooltip => isEs
      ? 'Rehacer (Ctrl+Shift+Z)'
      : 'Redo (Ctrl+Shift+Z)';
  String get exportPesShort => isEs ? 'Exportar .PES' : 'Export .PES';
  String get exportPesTooltip => isEs
      ? 'Exporta el plan de puntadas activo como archivo binario Brother #PES0001.'
      : 'Exports the active stitch plan as a binary Brother #PES0001 file.';
  String get exportShort => isEs ? 'Exportar' : 'Export';
  String get exportMenuTooltip => isEs
      ? 'Exporta el diseño en formato .PES (Brother), .DST (Tajima), .JEF (Janome), .EXP (Melco/Bernina) o .SVG (Vector).'
      : 'Exports the design in .PES (Brother), .DST (Tajima), .JEF (Janome), .EXP (Melco/Bernina), or .SVG (Vector) format.';
  String get exportFormatPesLabel => '.PES (Brother)';
  String get exportFormatDstLabel => '.DST (Tajima)';
  String get exportFormatJefLabel => '.JEF (Janome)';
  String get exportFormatExpLabel => '.EXP (Melco / Bernina)';
  String get exportFormatSvgLabel => '.SVG (Vector)';
  String get exportDstDialogTitle => isEs
      ? 'Exportar archivo de bordado Tajima .DST'
      : 'Export Tajima .DST Embroidery File';
  String get exportJefDialogTitle => isEs
      ? 'Exportar archivo de bordado Janome .JEF'
      : 'Export Janome .JEF Embroidery File';
  String get exportExpDialogTitle => isEs
      ? 'Exportar archivo de bordado Melco / Bernina .EXP'
      : 'Export Melco / Bernina .EXP Embroidery File';
  String get exportSvgDialogTitle => isEs
      ? 'Exportar capas vectoriales .SVG'
      : 'Export Vector Layers .SVG';
  String get saveProjectTooltip => isEs
      ? 'Guardar proyecto .ostitch (Ctrl+S)'
      : 'Save .ostitch project (Ctrl+S)';
  String get openProjectTooltip => isEs
      ? 'Abrir proyecto .ostitch (Ctrl+O)'
      : 'Open .ostitch project (Ctrl+O)';
  String get saveProjectDialogTitle => isEs
      ? 'Guardar proyecto de Open Stitch Studio (.ostitch)'
      : 'Save Open Stitch Studio Project (.ostitch)';
  String get openProjectDialogTitle => isEs
      ? 'Abrir proyecto de Open Stitch Studio (.ostitch)'
      : 'Open Open Stitch Studio Project (.ostitch)';
  String savedProjectMessage(String name) => isEs
      ? 'Proyecto guardado: $name'
      : 'Saved project: $name';
  String openedProjectMessage(String name) => isEs
      ? 'Proyecto abierto: $name'
      : 'Opened project: $name';
  String projectSaveFailed(Object e) => isEs
      ? 'Error al guardar el proyecto: $e'
      : 'Failed to save project: $e';
  String projectOpenFailed(Object e) => isEs
      ? 'Error al abrir el proyecto: $e'
      : 'Failed to open project: $e';
  String startupFileNotFound(String name) => isEs
      ? 'No se encontró el archivo de proyecto: $name'
      : 'Project file not found: $name';
  String startupProjectCorrupt(String name) => isEs
      ? 'El archivo de proyecto está dañado o no es un JSON válido: $name'
      : 'Project file is corrupt or invalid JSON: $name';
  String startupProjectUnsupportedVersion(int? found, int maxSupported) => isEs
      ? 'Versión de esquema .ostitch no compatible (${found ?? 'desconocida'}). Máxima soportada: v$maxSupported.'
      : 'Unsupported .ostitch schema version (${found ?? 'unknown'}). Maximum supported: v$maxSupported.';
  String get trueView => 'TrueView';
  String get trueViewTooltip => isEs
      ? 'TrueView: simula hilo 3D con brillo y sombra; desactiva para ver líneas planas.'
      : 'TrueView: simulates shaded 3D thread; disable for flat stitch lines.';
  String get vectors => isEs ? 'Vectores' : 'Vectors';
  String get vectorsTooltip => isEs
      ? 'Muestra los contornos vectoriales editables sobre las puntadas.'
      : 'Shows editable vector outlines over the stitches.';
  String get languageToggleTooltip => isEs
      ? 'Cambiar idioma a inglés (EN)'
      : 'Switch language to Spanish (ES)';
  String get newDesign => isEs ? 'Nuevo' : 'New';
  String get newDesignTooltip => isEs
      ? 'Limpia el diseño actual para empezar un proyecto nuevo.'
      : 'Clears the current design to start a new project.';
  String get selectPngSvgDialogTitle => isEs
      ? 'Seleccionar imagen PNG/JPG o SVG'
      : 'Select PNG/JPG or SVG file';
  String get customizeMachineOption =>
      isEs ? 'Configurar máquina / bastidor...' : 'Configure machine / hoop...';
  String get stitchEngineErrorTitle => isEs
      ? 'Error del motor Rust (open_stitch_core)'
      : 'Rust engine error (open_stitch_core)';

  // Left Vertical Toolbar
  String get toolSelect =>
      isEs ? 'Seleccionar / Mover (V)' : 'Select / Move (V)';
  String get toolSelectTooltip => isEs
      ? 'Seleccionar / Mover (V): haz clic para seleccionar objetos (Shift+clic múltiple) o arrastra para mover en el bastidor.'
      : 'Select / Move (V): click to select objects (Shift+click multi-select) or drag to move inside the hoop.';
  String get toolNodeEdit =>
      isEs ? 'Editar nodos (N)' : 'Node Edit (N)';
  String get toolNodeEditTooltip => isEs
      ? 'Editar nodos (N): selecciona una figura y arrastra sus vértices o rieles para regenerar puntadas al instante.'
      : 'Node Edit (N): select a shape and drag its vertices or rails to regenerate stitches live.';
  String get toolBoxSelect =>
      isEs ? 'Selección por área (M)' : 'Box Select (M)';
  String get toolBoxSelectTooltip => isEs
      ? 'Selección por área (M): arrastra un rectángulo para seleccionar múltiples objetos.'
      : 'Box Select (M): drag a rectangle to select multiple objects.';
  String get toolBezierTooltip => isEs
      ? 'Pluma / Curvas Bézier (B): clic para esquina, clic y arrastra para curva suave (Alt rompe simetría).'
      : 'Pen / Bézier Curves (B): click for corner, click-drag for smooth curve (Alt breaks symmetry).';
  String bezierDraftHint(int count) => isEs
      ? 'Pluma ($count nodos) · Arrastra para curva · Clic en inicio cierra · Enter termina · Retroceso deshace · Esc cancela'
      : 'Pen ($count anchors) · Drag for curve · Click start to close · Enter finish · Backspace undo · Esc cancel';
  String get bezierCloseFill => isEs ? 'Cerrar' : 'Close';
  String get bezierFinishOpen => isEs ? 'Abierto' : 'Open';
  String get bezierNodeCorner => isEs ? 'Esquina' : 'Corner';
  String get bezierNodeSmooth => isEs ? 'Suave' : 'Smooth';
  String get bezierNodeSymmetric => isEs ? 'Simétrico' : 'Symmetric';
  String get toolEraser =>
      isEs ? 'Borrador (E)' : 'Eraser (E)';
  String get toolEraserTooltip => isEs
      ? 'Borrador (E): haz clic o desliza sobre objetos no deseados para excluirlos.'
      : 'Eraser (E): click or drag over unwanted objects to exclude them.';
  String get toolPan =>
      isEs ? 'Mano / Desplazar (H)' : 'Pan (H)';
  String get toolPanTooltip => isEs
      ? 'Mano / Desplazar (H): arrastra para mover la vista del lienzo.'
      : 'Pan (H): drag to pan around the canvas viewport.';
  String get toolRunning =>
      isEs ? 'Pespunte / Puntada corrida (R)' : 'Running Stitch (R)';
  String get toolRunningTooltip => isEs
      ? 'Pespunte (R): haz clic para trazar una línea de puntada corrida (Enter / doble clic para terminar, Esc para cancelar).'
      : 'Running Stitch (R): click points to draw a running stitch path (Enter / double-click to finish, Esc to cancel).';
  String get toolSatin =>
      isEs ? 'Columna Satín / Plumetis (S)' : 'Satin Column (S)';
  String get toolSatinTooltip => isEs
      ? 'Columna Satín (S): haz clic para trazar el recorrido de una columna Satín (Enter / doble clic para terminar, Esc para cancelar).'
      : 'Satin Column (S): click points to draw a Satin column path (Enter / double-click to finish, Esc to cancel).';
  String get toolTatami =>
      isEs ? 'Relleno Tatami (F)' : 'Tatami Fill (F)';
  String get toolTatamiTooltip => isEs
      ? 'Relleno Tatami (F): haz clic en 3 o más puntos para dibujar un polígono relleno (Enter / doble clic para cerrar, Esc para cancelar).'
      : 'Tatami Fill (F): click 3+ points to draw a closed filled polygon (Enter / double-click to close, Esc to cancel).';
  String drawingHint(int pointCount, int minPoints) => isEs
      ? 'Clic para agregar puntos ($pointCount) · Enter / Doble clic para terminar · Esc cancelar'
      : 'Click to add points ($pointCount) · Enter / Double-click to finish · Esc to cancel';
  String get finishDrawing => isEs ? 'Finalizar' : 'Finish';
  String get cancelDrawing => isEs ? 'Cancelar' : 'Cancel';

  // Slow Redraw / Stitch-Out Simulator
  String get simulator => isEs ? 'Simulador' : 'Simulator';
  String get simulatorTooltip => isEs
      ? 'Simulador de bordado (Redibujo lento): observa cómo la aguja cose el diseño paso a paso.'
      : 'Stitch-Out Simulator (Slow Redraw): watch the needle stitch out the design step by step.';
  String get simulatorPlayTooltip =>
      isEs ? 'Reproducir simulación (Espacio)' : 'Play simulation (Space)';
  String get simulatorPauseTooltip =>
      isEs ? 'Pausar simulación (Espacio)' : 'Pause simulation (Space)';
  String get simulatorResetTooltip =>
      isEs ? 'Reiniciar al inicio (puntada 0)' : 'Reset to start (stitch 0)';
  String get simulatorSpeedLabel => isEs ? 'Velocidad' : 'Speed';
  String get simulatorCloseTooltip =>
      isEs ? 'Cerrar simulador' : 'Close simulator';
  String simulatorStitchCounter(int current, int total) =>
      isEs ? 'Puntada $current / $total' : 'Stitch $current / $total';

  // Canvas overlays
  String get canvasEmptyTitle => isEs
      ? 'Bastidor listo para digitalizar'
      : 'Hoop ready to digitize';
  String get canvasEmptySubtitle => isEs
      ? 'Importa un PNG/JPG (auto-trazado vtracer 1.0) o un SVG para generar puntadas con open_stitch_core.'
      : 'Import a PNG/JPG (vtracer 1.0 auto-trace) or an SVG to generate stitches with open_stitch_core.';
  String get nodeEditHint => isEs
      ? 'Modo nodos: doble clic / Ctrl+clic en borde agrega · arrastra mueve · Supr/clic derecho elimina'
      : 'Node mode: double-click / Ctrl+click edge to add · drag to move · Del/right-click to delete';
  String get deleteNode => isEs ? 'Eliminar nodo' : 'Delete node';
  String get deleteNodeMenuItem =>
      isEs ? 'Eliminar nodo (Supr)' : 'Delete node (Del)';
  String get deleteNodeMinVerticesTooltip => isEs
      ? 'Se requiere el mínimo de vértices para conservar la forma'
      : 'Minimum vertices required to keep this shape';

  // Sequence Panel (Right Top)
  String get sequenceHeader =>
      isEs ? 'SECUENCIA (COLOR)' : 'SEQUENCE (COLOR)';
  String get autorouteTooltip => isEs
      ? 'Auto-ordenar secuencia (autoroute MST): minimiza saltos y cortes (Salto / Corte) entre objetos.'
      : 'Auto-route sequence (MST): minimizes jumps and trims between objects.';
  String get moveUpTooltip => isEs ? 'Subir en orden de costura' : 'Move up';
  String get moveDownTooltip =>
      isEs ? 'Bajar en orden de costura' : 'Move down';
  String get showObjectTooltip => isEs ? 'Mostrar objeto' : 'Show object';
  String get hideObjectTooltip => isEs ? 'Ocultar objeto' : 'Hide object';
  String get lockObjectTooltip => isEs ? 'Bloquear objeto' : 'Lock object';
  String get unlockObjectTooltip => isEs ? 'Desbloquear objeto' : 'Unlock object';
  String get deleteObjectTooltip =>
      isEs ? 'Eliminar / excluir objeto' : 'Delete / exclude object';
  String get pickThreadColorTitle => isEs
      ? 'Elegir color de hilo Brother (64)'
      : 'Pick Brother Thread Color (64)';
  String get noObjectsYet => isEs
      ? 'Sin objetos todavía. Importa un PNG o SVG.'
      : 'No objects yet. Import a PNG or SVG.';
  String get dragToReorderTooltip =>
      isEs ? 'Arrastra para reordenar' : 'Drag to reorder';

  // Inspector Panel (Right Bottom)
  String get propertiesHeader => isEs ? 'PROPIEDADES' : 'PROPERTIES';
  String get globalTraceHeader =>
      isEs ? 'Trazado global (vtracer 1.0)' : 'Global Tracing (vtracer 1.0)';
  String get clusteringModeLabel =>
      isEs ? 'Algoritmo de agrupamiento' : 'Clustering Mode';
  String get clusteringColorCluster => 'ColorCluster';
  String get clusteringWatershed => 'Watershed';
  String get clusteringBinary => isEs ? 'Binario' : 'Binary';
  String get cutoutBadge => isEs ? 'Cutout sin solapes' : 'Seam-free Cutout';
  String get maxColorsLabel =>
      isEs ? 'Máximo de colores' : 'Max Colors';
  String get autoLabel => 'Auto';
  String get colorPrecisionLabel =>
      isEs ? 'Precisión de color' : 'Color Precision';
  String get filterSpeckleLabel =>
      isEs ? 'Filtro de motas' : 'Speckle Filter';
  String get removeBackgroundTitle =>
      isEs ? 'Eliminar fondo exterior' : 'Remove Exterior Background';
  String get snapDarkOutlinesTitle =>
      isEs ? 'Ajustar contornos oscuros a #20 Negro' : 'Snap Dark Outlines → #20 Black';
  String get retraceImageButton =>
      isEs ? 'Volver a trazar imagen' : 'Re-trace Image';
  String get documentSettingsHeader =>
      isEs ? 'Documento y bastidor' : 'Document & Hoop';

  // Stitch types (Wilcom / Ink/Stitch plain-language ES + EN)
  String get stitchTypeLabel => isEs ? 'Tipo de puntada' : 'Stitch Type';
  String get studioTatamiShort => 'Tatami';
  String get studioTatamiOutlineShort => isEs ? 'Tatami+Borde' : 'Tatami+Edge';
  String get studioSatinShort => isEs ? 'Satín' : 'Satin';
  String get studioRunningShort => isEs ? 'Pespunte' : 'Running';
  String get studioTatamiLabel =>
      isEs ? 'Tatami / Relleno' : 'Tatami / Fill';
  String get studioTatamiOutlineLabel =>
      isEs ? 'Tatami / Relleno + Contorno' : 'Tatami / Fill + Outline';
  String get studioSatinLabel =>
      isEs ? 'Satín / Plumetis' : 'Satin / Column';
  String get studioRunningLabel =>
      isEs ? 'Pespunte / Puntada corrida' : 'Running Stitch';
  String get studioTatamiTooltip => isEs
      ? 'Tatami / Relleno: filas paralelas escalonadas para cubrir áreas sólidas sin huecos.'
      : 'Tatami / Fill: staggered parallel rows for solid coverage over larger areas.';
  String get studioTatamiOutlineTooltip => isEs
      ? 'Tatami / Relleno + Contorno: combina relleno Tatami interior con un borde de Pespunte / Puntada corrida.'
      : 'Tatami / Fill + Outline: combines interior Tatami fill with a Running Stitch border.';
  String get studioSatinTooltip => isEs
      ? 'Satín / Plumetis: columna continua en zigzag ideal para bordes, letras y trazos angostos.'
      : 'Satin / Column: smooth side-to-side zig-zag column ideal for borders, lettering, and narrow shapes.';
  String get studioRunningTooltip => isEs
      ? 'Pespunte / Puntada corrida: línea sencilla continua (o triple) para contornos y detalles finos.'
      : 'Running Stitch: single (or triple/bean) continuous line for outlines and fine details.';

  // Stitch parameters
  String get stitchAngleLabel =>
      isEs ? 'Ángulo de puntada' : 'Stitch Angle';
  String get stitchAngleTooltip => isEs
      ? 'Dirección de las filas Tatami (0°–180°). Variar ángulos entre capas reduce el fruncido.'
      : 'Direction of Tatami rows (0°–180°). Varying angles between layers reduces puckering.';
  String get staggerRowsLabel =>
      isEs ? 'Escalonado (filas)' : 'Stagger Rows';
  String get pullCompLabel =>
      isEs ? 'Compensación de tire' : 'Pull Compensation';
  String get pullCompTooltip => isEs
      ? 'Compensación de tire (encogimiento): ensancha la puntada en el eje de tiro del hilo para evitar huecos.'
      : 'Pull Compensation: slightly widens stitches along thread pull axis to prevent gaps.';
  String get pushCompLabel =>
      isEs ? 'Compensación de empuje' : 'Push Compensation';
  String get expandShapeLabel =>
      isEs ? 'Expandir forma' : 'Shape Expand';
  String get underlayHeader => isEs ? 'Refuerzo (Underlay)' : 'Underlay';
  String get tatamiUnderlayTitle =>
      isEs ? 'Refuerzo Tatami' : 'Tatami Underlay';
  String get tatamiUnderlayTooltip => isEs
      ? 'Refuerzo Tatami cruzado: capa base ligera con ángulo perpendicular antes del relleno superior.'
      : 'Cross-angle Tatami underlay: lightweight foundation sewn before the top fill.';
  String get underpathTitle =>
      isEs ? 'Desplazamiento interior (Underpath)' : 'Interior Underpath';
  String get underpathTooltip => isEs
      ? 'Mantiene los recorridos ocultos dentro del relleno en lugar de caminar por el borde visible.'
      : 'Routes travel stitches inside the fill region instead of along the visible edge.';
  String get lockStitchesTitle =>
      isEs ? 'Puntadas de remate (inicio/fin)' : 'Lock Stitches (Tie-in/Tie-off)';
  String get lockStitchesTooltip => isEs
      ? 'Añade micro-remates automáticos alrededor de cortes (Salto / Corte) y cambios de color para evitar que se descosa.'
      : 'Adds automatic tie-in and tie-off lock stitches around trims and color changes.';
  String get satinMethodLabel =>
      isEs ? 'Método Satín / Plumetis' : 'Satin Method';
  String get satinMethodSatin => isEs ? 'Satín' : 'Satin';
  String get satinMethodZigzag => 'Zigzag';
  String get satinMethodEStitch => isEs ? 'Puntada E' : 'E-Stitch';
  String get satinMethodSStitch => isEs ? 'Puntada S' : 'S-Stitch';
  String get satinContourUnderlayTitle =>
      isEs ? 'Refuerzo de contorno' : 'Contour Underlay';
  String get satinZigzagUnderlayTitle =>
      isEs ? 'Refuerzo Zigzag (Alemán)' : 'Zigzag (German) Underlay';
  String get satinSplitMethodLabel =>
      isEs ? 'División de puntada larga' : 'Long-Stitch Split';
  String get satinSplitDefault => isEs ? 'Estándar' : 'Default';
  String get satinSplitSimple => 'Simple';
  String get satinSplitStaggered => isEs ? 'Escalonada' : 'Staggered';
  String get runningLengthLabel =>
      isEs ? 'Largo de pespunte' : 'Running Stitch Length';
  String get curveToleranceLabel =>
      isEs ? 'Tolerancia de curva' : 'Curve Tolerance';
  String get beanRepeatsLabel =>
      isEs ? 'Repeticiones (Puntada triple)' : 'Bean Repeats';
  String get batchColorLabel =>
      isEs ? 'Color de hilo (lote)' : 'Thread Color (Batch)';
  String get applyColorTooltip =>
      isEs ? 'Cambiar color de hilo Brother' : 'Change Brother thread color';

  // Bottom Status Bar
  String statusStitches(int count) =>
      isEs ? 'Puntadas: $count' : 'Stitches: $count';
  String statusJumpsTrims(int count) =>
      isEs ? 'Salto / Corte: $count' : 'Jumps / Trims: $count';
  String get statusHoopOk => 'OK';
  String get statusHoopOverflow =>
      isEs ? 'Excede el bastidor' : 'Overflow';
  String cursorLabel(double x, double y) =>
      'X: ${x.toStringAsFixed(1)}  Y: ${y.toStringAsFixed(1)} mm';
  String get zoomResetTooltip =>
      isEs ? 'Clic para ajustar el bastidor a la vista' : 'Click to fit hoop to view';

  // Quick Stitch Angle Presets & Vector | Stitch Dual Mode
  String anglePresetTooltip(int deg) => isEs
      ? 'Ajustar ángulo de puntada a $deg°'
      : 'Set stitch angle to $deg°';
  String get mixedAngleLabel => isEs ? 'Mixto' : 'Mixed';
  String get vectorLayersHeader =>
      isEs ? 'CAPAS VECTORIALES' : 'VECTOR LAYERS';
  String get vectorShapeHeader =>
      isEs ? 'Forma vectorial' : 'Vector Shape';
  String vectorGeometrySummary(int paths, int nodes) => isEs
      ? '$paths trazos · $nodes nodos'
      : '$paths paths · $nodes nodes';
  String vectorNodesCount(int nodes) =>
      isEs ? '$nodes nodos' : '$nodes nodes';
  String get editNodesAction =>
      isEs ? 'Editar nodos (N)' : 'Edit Nodes (N)';
  String get objectLocked => isEs ? 'Bloqueado' : 'Locked';
  String get transformAlignHeader =>
      isEs ? 'Transformar y alinear' : 'Transform & Align';
  String get flipHorizontal => isEs ? 'Espejo H' : 'Flip H';
  String get flipVertical => isEs ? 'Espejo V' : 'Flip V';
  String get flipHorizontalTooltip => isEs
      ? 'Voltear horizontalmente'
      : 'Flip horizontally';
  String get flipVerticalTooltip => isEs
      ? 'Voltear verticalmente'
      : 'Flip vertically';
  String get alignLeftTooltip =>
      isEs ? 'Alinear a la izquierda' : 'Align left';
  String get alignCenterHTooltip =>
      isEs ? 'Centrar horizontalmente' : 'Align center horizontally';
  String get alignRightTooltip =>
      isEs ? 'Alinear a la derecha' : 'Align right';
  String get alignTopTooltip =>
      isEs ? 'Alinear arriba' : 'Align top';
  String get alignCenterVTooltip =>
      isEs ? 'Centrar verticalmente' : 'Align center vertically';
  String get alignBottomTooltip =>
      isEs ? 'Alinear abajo' : 'Align bottom';
  String get groupSelectedAction => isEs ? 'Agrupar' : 'Group';
  String get ungroupSelectedAction => isEs ? 'Desagrupar' : 'Ungroup';
  String selectGroupAction(String groupId) =>
      isEs ? 'Seleccionar grupo $groupId' : 'Select group $groupId';
  String get switchToStitchModeButton =>
      isEs ? 'Ir a modo Bordado' : 'Switch to Stitch mode';
  String get switchToVectorModeButton =>
      isEs ? 'Ir a modo Vector (re-trazar)' : 'Switch to Vector mode (re-trace)';
  String get stitchSummaryHeader =>
      isEs ? 'Resumen de bordado' : 'Stitch Summary';
  String get autorouteButton =>
      isEs ? 'Auto-ordenar secuencia (MST)' : 'Auto-route Sequence (MST)';
  String get stitchSummaryEmpty => isEs
      ? 'Selecciona un objeto en el lienzo o en la lista para editar puntadas, ángulo, densidad y refuerzos.'
      : 'Select an object on the canvas or sequence list to edit stitch type, angle, density, and underlay.';
  String stitchSummaryColors(int blocks) =>
      isEs ? 'Bloques de color: $blocks' : 'Color blocks: $blocks';

  // Phase 7: Vector Primitives, Boolean Ops & Path Simplification
  String get toolRectTooltip => isEs
      ? 'Rectángulo (U): arrastra para dibujar un rectángulo (Shift para cuadrado).'
      : 'Rectangle (U): drag to draw a rectangle (Shift for square).';
  String get toolEllipseTooltip => isEs
      ? 'Elipse / Círculo (O): arrastra para dibujar una elipse (Shift para círculo).'
      : 'Ellipse / Circle (O): drag to draw an ellipse (Shift for circle).';
  String get toolPolygonTooltip => isEs
      ? 'Polígono / Estrella (P): arrastra para dibujar un polígono regular o estrella.'
      : 'Polygon / Star (P): drag to draw a regular polygon or star.';
  String get shapeHintRect => isEs
      ? 'Rectángulo: arrastra en el bastidor (Shift = cuadrado)'
      : 'Rectangle: drag on hoop (Shift = square)';
  String get shapeHintEllipse => isEs
      ? 'Elipse: arrastra en el bastidor (Shift = círculo)'
      : 'Ellipse: drag on hoop (Shift = circle)';
  String get shapeHintPolygon => isEs
      ? 'Polígono: arrastra en el bastidor (Shift = proporcional)'
      : 'Polygon: drag on hoop (Shift = proportional)';
  String get shapeHintStar => isEs
      ? 'Estrella: arrastra en el bastidor (Shift = proporcional)'
      : 'Star: drag on hoop (Shift = proportional)';
  String get shapeModePolygon => isEs ? 'Polígono' : 'Polygon';
  String get shapeModeStar => isEs ? 'Estrella' : 'Star';
  String get shapeSidesLabel => isEs ? 'Lados' : 'Sides';
  String get shapeInnerRatioLabel => isEs ? 'Radio int.' : 'Inner ratio';

  String get booleanOpsHeader =>
      isEs ? 'Operaciones booleanas' : 'Boolean Operations';
  String get booleanUnion => isEs ? 'Unión' : 'Union';
  String get booleanSubtract => isEs ? 'Restar' : 'Subtract';
  String get booleanIntersect => isEs ? 'Intersección' : 'Intersect';
  String get booleanUnionTooltip => isEs
      ? 'Une 2 o más formas cerradas en un solo contorno.'
      : 'Combines 2+ closed shapes into one outline.';
  String get booleanSubtractTooltip => isEs
      ? 'Recorta las formas superiores de la forma base (diferencia).'
      : 'Cuts upper shapes out of the base shape (difference).';
  String get booleanIntersectTooltip => isEs
      ? 'Conserva únicamente el área donde se solapan las formas.'
      : 'Keeps only the overlapping area shared by the shapes.';
  String get booleanEmptyResultMessage => isEs
      ? 'La operación booleana produjo un resultado vacío (sin cambios).'
      : 'Boolean operation produced an empty result (no changes made).';

  String get simplifyPathHeader =>
      isEs ? 'Simplificar trazado (RDP)' : 'Simplify Path (RDP)';
  String get simplifyToleranceLabel => isEs ? 'Tolerancia' : 'Tolerance';
  String get simplifyToleranceTooltip => isEs
      ? 'Tolerancia Ramer–Douglas–Peucker en milímetros. Mayor valor = menos nodos y curvas más limpias.'
      : 'Ramer–Douglas–Peucker tolerance in millimeters. Higher value = fewer nodes and cleaner curves.';
  String get simplifyPathAction =>
      isEs ? 'Simplificar trazado' : 'Simplify Path';
  String simplifiedNodesMessage(int before, int after) => isEs
      ? 'Trazado simplificado: $before → $after nodos'
      : 'Path simplified: $before → $after nodes';
  String get simplifyNoChangeMessage => isEs
      ? 'Sin nodos eliminables con esta tolerancia.'
      : 'No nodes removed at this tolerance.';

  // =========================================================================
  // Phase 8 Milestone B: Classic Desktop Menu Bar, Shortcuts & About
  // =========================================================================

  String get menuFile => isEs ? 'Archivo' : 'File';
  String get menuEdit => isEs ? 'Editar' : 'Edit';
  String get menuView => isEs ? 'Ver' : 'View';
  String get menuObject => isEs ? 'Objeto' : 'Object';
  String get menuStitch => isEs ? 'Bordado' : 'Stitch';
  String get menuWindow => isEs ? 'Ventana' : 'Window';
  String get menuHelp => isEs ? 'Ayuda' : 'Help';

  // File menu
  String get menuNewProject => isEs ? 'Nuevo proyecto' : 'New Project';
  String get menuOpenProject => isEs ? 'Abrir (.ostitch)...' : 'Open (.ostitch)...';
  String get menuSaveProject => isEs ? 'Guardar' : 'Save';
  String get menuSaveProjectAs => isEs ? 'Guardar como...' : 'Save As...';
  String get menuImportPngSvg => isEs ? 'Importar (PNG/SVG)...' : 'Import (PNG/SVG)...';
  String get menuExportSubmenu => isEs ? 'Exportar' : 'Export';
  String get menuSettings => isEs ? 'Configuración...' : 'Settings...';
  String get menuExit => isEs ? 'Salir' : 'Exit';

  // Edit menu
  String get menuUndo => isEs ? 'Deshacer' : 'Undo';
  String get menuRedo => isEs ? 'Rehacer' : 'Redo';
  String get menuDuplicate => isEs ? 'Duplicar' : 'Duplicate';
  String get menuSelectAll => isEs ? 'Seleccionar todo' : 'Select All';
  String get menuDelete => isEs ? 'Eliminar' : 'Delete';
  String get menuClearSelection => isEs ? 'Limpiar selección' : 'Clear Selection';

  // View menu
  String get menuZoomIn => isEs ? 'Acercar' : 'Zoom In';
  String get menuZoomOut => isEs ? 'Alejar' : 'Zoom Out';
  String get menuFitHoop => isEs ? 'Ajustar bastidor' : 'Fit Hoop';
  String get menuToggleGrid => isEs ? 'Cuadrícula' : 'Grid';
  String get menuToggleRulers => isEs ? 'Reglas' : 'Rulers';
  String get menuToggleTrueView => 'TrueView';
  String get menuToggleNeedleDrops => isEs ? 'Pinchazos de aguja' : 'Needle Drops';
  String get menuToggleJumps => isEs ? 'Saltos / Cortes' : 'Jumps / Trims';
  String get menuToggleVectors => isEs ? 'Contornos vectoriales' : 'Vector Outlines';
  String get menuToggleSimulator => isEs ? 'Simulador de bordado' : 'Stitch Simulator';

  // Object / Path menu
  String get menuGroup => isEs ? 'Agrupar' : 'Group';
  String get menuUngroup => isEs ? 'Desagrupar' : 'Ungroup';
  String get menuFlipH => isEs ? 'Voltear horizontalmente' : 'Flip Horizontal';
  String get menuFlipV => isEs ? 'Voltear verticalmente' : 'Flip Vertical';
  String get menuAlignSubmenu => isEs ? 'Alinear' : 'Align';
  String get menuAlignLeft => isEs ? 'Izquierda' : 'Left';
  String get menuAlignCenterH => isEs ? 'Centro horizontal' : 'Center';
  String get menuAlignRight => isEs ? 'Derecha' : 'Right';
  String get menuAlignTop => isEs ? 'Arriba' : 'Top';
  String get menuAlignMiddleV => isEs ? 'Centro vertical' : 'Middle';
  String get menuAlignBottom => isEs ? 'Abajo' : 'Bottom';
  String get menuBooleanOpsSubmenu =>
      isEs ? 'Operaciones booleanas' : 'Boolean Operations';
  String get menuSimplifyPath => isEs ? 'Simplificar trazado' : 'Simplify Path';

  // Stitch menu
  String get menuAutoroute =>
      isEs ? 'Auto-secuencia (MST)' : 'Auto-Sequence (MST)';
  String get menuSwitchVectorMode =>
      isEs ? 'Modo Vector' : 'Vector Mode';
  String get menuSwitchStitchMode =>
      isEs ? 'Modo Bordado' : 'Stitch Mode';
  String get menuQuickAnglesSubmenu =>
      isEs ? 'Ángulos rápidos' : 'Quick Angle Presets';

  // Window menu
  String get menuSequencePanel =>
      isEs ? 'Panel de secuencia' : 'Sequence Panel';
  String get menuPropertiesPanel =>
      isEs ? 'Panel de propiedades' : 'Properties Panel';
  String get menuResetLayout =>
      isEs ? 'Restablecer diseño' : 'Reset Workspace Layout';

  // Help menu & dialogs
  String get menuKeyboardShortcuts =>
      isEs ? 'Atajos de teclado' : 'Keyboard Shortcuts';
  String get menuAbout =>
      isEs ? 'Acerca de Open Stitch Studio' : 'About Open Stitch Studio';
  String get closeButton => isEs ? 'Cerrar' : 'Close';

  String get shortcutsDialogTitle =>
      isEs ? 'Atajos de teclado' : 'Keyboard Shortcuts';
  String get shortcutsCatFileEdit =>
      isEs ? 'Archivo y edición' : 'File & Edit';
  String get shortcutsCatView => isEs ? 'Vista y lienzo' : 'View & Canvas';
  String get shortcutsCatVectorTools =>
      isEs ? 'Herramientas Vector' : 'Vector Tools';
  String get shortcutsCatStitchTools =>
      isEs ? 'Herramientas Bordado' : 'Stitch Tools';
  String get shortcutsCatNodeEdit =>
      isEs ? 'Edición de nodos' : 'Node Edit';

  String get aboutVersionLabel => 'v0.9.0';
  String get aboutSubtitle => isEs
      ? 'Estudio de diseño vectorial y digitalizado de bordado 100 % offline.'
      : '100% offline vector design and embroidery digitizing studio.';
  String get aboutRustCoreLabel =>
      isEs ? 'Motor Rust (open_stitch_core)' : 'Rust Core (open_stitch_core)';
  String aboutRustCoreActive(String version) => isEs
      ? 'Activo (v$version)'
      : 'Active (v$version)';
  String get aboutRustCoreStandby => isEs
      ? 'Listo bajo demanda'
      : 'Standby (loads on demand)';
  String get aboutLicenseLabel =>
      isEs ? 'Licencia: MIT' : 'License: MIT';

  // =========================================================================
  // Phase 8 Milestone D: Snapping & Smart Guides
  // =========================================================================

  String get menuSnapToGrid =>
      isEs ? 'Ajustar a cuadrícula' : 'Snap to Grid';
  String get menuSnapToPoints =>
      isEs ? 'Ajustar a puntos/nodos' : 'Snap to Point/Node';
  String get menuSmartGuides =>
      isEs ? 'Guías inteligentes' : 'Smart Guides';
  String get menuGridSpacing =>
      isEs ? 'Espaciado de cuadrícula' : 'Grid Spacing';
  String get snapGridTooltip => isEs
      ? 'Ajustar a cuadrícula (mantén Alt para omitir temporalmente).'
      : 'Snap to Grid (hold Alt to temporarily bypass).';
  String get snapPointsTooltip => isEs
      ? 'Ajustar a puntos y nodos (mantén Alt para omitir temporalmente).'
      : 'Snap to Point/Node (hold Alt to temporarily bypass).';
  String gridSpacingTooltip(double mm) => isEs
      ? 'Espaciado de cuadrícula: ${mm.toInt()} mm'
      : 'Grid spacing: ${mm.toInt()} mm';

  // =========================================================================
  // Phase 8 Milestone E: Live Stroke & Fill Appearance Panel
  // =========================================================================

  String get appearanceHeader => isEs ? 'Apariencia' : 'Appearance';
  String get appearanceFillLabel => isEs ? 'Relleno' : 'Fill';
  String get appearanceStrokeLabel => isEs ? 'Trazo' : 'Stroke';
  String get appearanceNoneLabel => isEs ? 'Ninguno' : 'None';
  String get appearanceStrokeWidthLabel =>
      isEs ? 'Grosor de trazo' : 'Stroke Width';
  String get appearanceFillColorTooltip =>
      isEs ? 'Cambiar color de relleno' : 'Change fill color';
  String get appearanceStrokeColorTooltip =>
      isEs ? 'Cambiar color de trazo' : 'Change stroke color';
  String get appearanceNonDestructiveNote => isEs
      ? 'El estilo de trazo/relleno es solo vectorial y se conserva en .SVG/.ostitch sin alterar las puntadas.'
      : 'Stroke/fill styling is vector-only and preserved in .SVG/.ostitch without altering stitches.';

  // =========================================================================
  // Phase 8.5 (v0.8.5): Menu Tooltips, Responsive Controls, Tabs & Auto-Save
  // =========================================================================

  // Desktop Menu Bar item tooltips
  String get menuNewProjectTooltip => isEs
      ? 'Abre un proyecto nuevo en una pestaña limpia sin cerrar tu trabajo actual (Ctrl+N).'
      : 'Opens a new project in a fresh tab without closing your current work (Ctrl+N).';
  String get menuSaveProjectAsTooltip => isEs
      ? 'Guarda una copia del proyecto actual en otro archivo .ostitch (Ctrl+Shift+S).'
      : 'Saves a copy of the current project to a new .ostitch file (Ctrl+Shift+S).';
  String get exportFormatPesTooltip => isEs
      ? 'Exporta el plan de puntadas para máquinas Brother (#PES0001).'
      : 'Exports the stitch plan for Brother embroidery machines (#PES0001).';
  String get exportFormatDstTooltip => isEs
      ? 'Exporta el plan de puntadas en formato industrial Tajima .DST.'
      : 'Exports the stitch plan in industrial Tajima .DST format.';
  String get exportFormatJefTooltip => isEs
      ? 'Exporta el plan de puntadas para máquinas Janome .JEF.'
      : 'Exports the stitch plan for Janome .JEF machines.';
  String get exportFormatExpTooltip => isEs
      ? 'Exporta el plan de puntadas en formato Melco / Bernina .EXP.'
      : 'Exports the stitch plan in Melco / Bernina .EXP format.';
  String get exportFormatSvgTooltip => isEs
      ? 'Exporta las capas vectoriales con su relleno y trazo actuales en formato .SVG.'
      : 'Exports vector layers with current fill and stroke styling as .SVG.';
  String get menuSettingsTooltip => isEs
      ? 'Abre preferencias de idioma, tema, máquina/bastidor y autoguardado.'
      : 'Opens language, theme, machine/hoop, and auto-save preferences.';
  String get menuExitTooltip => isEs
      ? 'Cierra Open Stitch Studio (pide confirmar si hay cambios sin guardar).'
      : 'Closes Open Stitch Studio (prompts if there are unsaved changes).';

  String get menuDuplicateTooltip => isEs
      ? 'Duplica los objetos seleccionados con un desplazamiento de +3 mm (Ctrl+D).'
      : 'Duplicates selected objects offset by +3 mm inside the hoop (Ctrl+D).';
  String get menuSelectAllTooltip => isEs
      ? 'Selecciona todos los objetos activos del diseño (Ctrl+A).'
      : 'Selects all active objects in the design (Ctrl+A).';
  String get menuDeleteTooltip => isEs
      ? 'Excluye los objetos seleccionados del diseño (puedes restaurarlos luego).'
      : 'Excludes selected objects from the design (can be restored later).';
  String get menuClearSelectionTooltip => isEs
      ? 'Deselecciona todos los objetos y cancela el trazo activo (Esc).'
      : 'Clears the active selection and cancels any active draft (Esc).';

  String get menuZoomInTooltip => isEs
      ? 'Acerca la vista del lienzo (Ctrl++).'
      : 'Zooms in on the canvas viewport (Ctrl++).';
  String get menuZoomOutTooltip => isEs
      ? 'Aleja la vista del lienzo (Ctrl+-).'
      : 'Zooms out of the canvas viewport (Ctrl+-).';
  String get menuToggleGridTooltip => isEs
      ? 'Muestra u oculta la cuadrícula milimétrica de referencia en el lienzo.'
      : 'Shows or hides the reference millimeter grid on the canvas.';
  String get menuToggleRulersTooltip => isEs
      ? 'Muestra u oculta las reglas milimétricas superior e izquierda.'
      : 'Shows or hides the top and left millimeter rulers.';
  String get menuToggleNeedleDropsTooltip => isEs
      ? 'Muestra los puntos exactos donde entra la aguja en la tela.'
      : 'Displays exact needle entry points along every stitch.';
  String get menuToggleJumpsTooltip => isEs
      ? 'Muestra saltos (cian) y cortes de hilo (magenta) de alto contraste sobre las puntadas.'
      : 'Displays high-contrast jumps (cyan) and trims (magenta) over stitches.';
  String get menuSmartGuidesTooltip => isEs
      ? 'Muestra guías automáticas al alinear con otros objetos o el centro del bastidor.'
      : 'Shows alignment guides when snapping to other objects or hoop center.';
  String get hoopToggleTooltip => isEs
      ? 'Muestra u oculta el contorno y dimensiones del bastidor de bordado.'
      : 'Shows or hides the embroidery hoop outline and dimensions.';
  String fabricToggleTooltip(bool isLight) => isEs
      ? (isLight
          ? 'Cambiar fondo del bastidor a Estudio oscuro.'
          : 'Cambiar fondo del bastidor a Tela clara.')
      : (isLight
          ? 'Switch hoop background to Dark Studio.'
          : 'Switch hoop background to Light Fabric.');

  String get menuGroupTooltip => isEs
      ? 'Agrupa 2 o más objetos seleccionados para moverlos o seleccionarlos juntos (Ctrl+G).'
      : 'Groups 2 or more selected objects together (Ctrl+G).';
  String get menuUngroupTooltip => isEs
      ? 'Separa los grupos seleccionados en objetos individuales (Ctrl+Shift+G).'
      : 'Splits selected groups back into individual objects (Ctrl+Shift+G).';
  String get menuSimplifyPathTooltip => isEs
      ? 'Reduce nodos innecesarios manteniendo la silueta del trazado.'
      : 'Reduces unnecessary nodes while preserving the path silhouette.';

  String get menuSequencePanelTooltip => isEs
      ? 'Muestra u oculta el panel de secuencia y capas.'
      : 'Shows or hides the sequence and layers panel.';
  String get menuPropertiesPanelTooltip => isEs
      ? 'Muestra u oculta el inspector de propiedades.'
      : 'Shows or hides the properties inspector panel.';
  String get menuResetLayoutTooltip => isEs
      ? 'Restaura ambos paneles laterales y centra el bastidor.'
      : 'Restores both right-hand panels and fits the hoop to view.';

  String get menuKeyboardShortcutsTooltip => isEs
      ? 'Consulta la lista completa de atajos de teclado.'
      : 'View the full list of keyboard shortcuts.';
  String get menuAboutTooltip => isEs
      ? 'Muestra la versión de Open Stitch Studio y el estado del motor Rust.'
      : 'Displays the Open Stitch Studio version and Rust core status.';

  // Canvas HUD tooltips
  String get decreaseSidesTooltip =>
      isEs ? 'Reducir lados' : 'Decrease sides';
  String get increaseSidesTooltip =>
      isEs ? 'Aumentar lados' : 'Increase sides';
  String get decreaseInnerRatioTooltip =>
      isEs ? 'Reducir radio interior' : 'Decrease inner ratio';
  String get increaseInnerRatioTooltip =>
      isEs ? 'Aumentar radio interior' : 'Increase inner ratio';
  String get hoopStatusTooltipOk => isEs
      ? 'El diseño cabe dentro del área del bastidor seleccionado.'
      : 'Design fits within the selected embroidery hoop bounds.';
  String get hoopStatusTooltipOverflow => isEs
      ? 'El diseño sobrepasa los bordes del bastidor; redúcelo o cambia de máquina.'
      : 'Design exceeds the selected hoop bounds; scale down or pick a larger hoop.';

  // Project Tabs & Unsaved Changes Confirmation
  String untitledProjectTab(int n) =>
      isEs ? 'Sin título $n' : 'Untitled $n';
  String get newTabTooltip => isEs
      ? 'Nuevo proyecto en pestaña (Ctrl+N)'
      : 'New project tab (Ctrl+N)';
  String get closeTabTooltip => isEs
      ? 'Cerrar pestaña (Ctrl+W)'
      : 'Close tab (Ctrl+W)';
  String get unsavedChangesTitle =>
      isEs ? 'Cambios sin guardar' : 'Unsaved Changes';
  String unsavedCloseTabBody(String name) => isEs
      ? '¿Deseas guardar los cambios de "$name" antes de cerrar esta pestaña?'
      : 'Do you want to save changes to "$name" before closing this tab?';
  String unsavedReplaceProjectBody(String name) => isEs
      ? '"$name" tiene cambios sin guardar. ¿Deseas guardarlos antes de reemplazar el diseño?'
      : '"$name" has unsaved changes. Save them before replacing the design?';
  String unsavedExitAppBody(int dirtyCount, String? singleName) => isEs
      ? (dirtyCount == 1 && singleName != null
          ? '"$singleName" tiene cambios sin guardar. ¿Deseas guardarlos antes de salir?'
          : 'Hay $dirtyCount pestañas con cambios sin guardar. ¿Deseas guardarlas antes de salir?')
      : (dirtyCount == 1 && singleName != null
          ? '"$singleName" has unsaved changes. Save before exiting?'
          : 'There are $dirtyCount tabs with unsaved changes. Save them before exiting?');
  String get actionSave => isEs ? 'Guardar' : 'Save';
  String get actionDontSave => isEs ? 'No guardar' : "Don't Save";
  String get actionCancel => isEs ? 'Cancelar' : 'Cancel';

  // Auto-Save & Crash Recovery
  String get autoSaveTitle =>
      isEs ? 'Autoguardado y recuperación' : 'Auto-Save & Recovery';
  String get autoSaveSubtitle => isEs
      ? 'Guarda copias silenciosas en segundo plano para recuperar pestañas con cambios si la app se cierra inesperadamente.'
      : 'Silently saves background recovery snapshots so dirty tabs can be restored after an unexpected exit.';
  String get autoSaveEnabledLabel => isEs
      ? 'Activar autoguardado en segundo plano'
      : 'Enable background auto-save';
  String get autoSaveIntervalLabel =>
      isEs ? 'Intervalo de autoguardado' : 'Auto-save interval';
  String autoSaveMinutesOption(int min) => '$min min';
  String get recoveryDialogTitle => isEs
      ? 'Recuperar proyectos no guardados'
      : 'Recover Unsaved Projects';
  String recoveryDialogBody(int count) => isEs
      ? (count == 1
          ? 'Se encontró 1 proyecto autoguardado de una sesión anterior cerrada inesperadamente. ¿Deseas restaurarlo?'
          : 'Se encontraron $count proyectos autoguardados de una sesión anterior cerrada inesperadamente. ¿Deseas restaurarlos?')
      : (count == 1
          ? 'Found 1 auto-saved project from a previous session that closed unexpectedly. Would you like to restore it?'
          : 'Found $count auto-saved projects from a previous session that closed unexpectedly. Would you like to restore them?');
  String get recoveryRestoreAction => isEs ? 'Restaurar' : 'Restore';
  String get recoveryDiscardAction => isEs ? 'Descartar' : 'Discard';
  String recoveryRestoredMessage(int count) => isEs
      ? (count == 1
          ? 'Se restauró 1 proyecto desde la copia de recuperación.'
          : 'Se restauraron $count proyectos desde la copia de recuperación.')
      : (count == 1
          ? 'Restored 1 project from recovery snapshot.'
          : 'Restored $count projects from recovery snapshots.');

  // Grid Spacing Off / Free
  String get gridSpacingOffShort => isEs ? 'Libre' : 'Off';
  String get gridSpacingOffMenuLabel =>
      isEs ? 'Libre (sin ajuste)' : 'Off (Free)';
  String get gridSpacingOffTooltip => isEs
      ? 'Ajuste a cuadrícula desactivado (colocación libre submilimétrica).'
      : 'Grid snap off (free sub-millimeter placement).';

  // File → Open Recent
  String get menuOpenRecent => isEs ? 'Abrir reciente' : 'Open Recent';
  String get menuNoRecentProjects =>
      isEs ? 'Sin proyectos recientes' : 'No recent projects';
  String get menuClearRecent => isEs ? 'Limpiar recientes' : 'Clear Recent';
  String get menuClearRecentTooltip => isEs
      ? 'Elimina todos los elementos del historial de proyectos recientes.'
      : 'Clears all entries from the recent projects list.';
  String get recentAutoSaveBadge => isEs ? 'Autoguardado' : 'Auto-Save';
  String recentFileNotFound(String name) => isEs
      ? 'No se encontró el proyecto "$name" en disco.'
      : 'Could not find project "$name" on disk.';
  String recentSnapshotRestored(String name) => isEs
      ? 'Copia autoguardada restaurada: $name'
      : 'Restored auto-save snapshot: $name';

  // Expanded Auto-Save & Recovery Settings
  String get autoSaveMaxPerProjectLabel => isEs
      ? 'Máx. autoguardados por proyecto'
      : 'Max auto-saves per project';
  String get autoSaveFolderLabel =>
      isEs ? 'Carpeta de autoguardado' : 'Auto-save folder location';
  String get autoSaveFolderDefaultBadge =>
      isEs ? 'Predeterminada' : 'Default';
  String get autoSaveFolderCustomBadge =>
      isEs ? 'Personalizada' : 'Custom';
  String get autoSaveChangeFolderAction =>
      isEs ? 'Cambiar carpeta...' : 'Change Folder...';
  String get autoSaveResetFolderAction =>
      isEs ? 'Restablecer' : 'Reset to Default';
  String get autoSaveOpenFolderAction =>
      isEs ? 'Abrir carpeta' : 'Open Folder';
  String get autoSavePickFolderTitle => isEs
      ? 'Seleccionar carpeta de autoguardado'
      : 'Select Auto-Save Folder';
  String get autoSaveHistoryTitle =>
      isEs ? 'Historial de autoguardados' : 'Auto-Save History';
  String get autoSaveHistoryEmpty => isEs
      ? 'Aún no hay copias de autoguardado almacenadas.'
      : 'No auto-save snapshots stored yet.';
  String get autoSaveRestoreTooltip => isEs
      ? 'Abrir / Restaurar copia en una pestaña'
      : 'Open / Restore snapshot in a tab';
  String get autoSaveDeleteTooltip => isEs
      ? 'Eliminar esta copia autoguardada'
      : 'Delete this auto-save snapshot';
  String get autoSaveRefreshTooltip =>
      isEs ? 'Actualizar lista' : 'Refresh list';

  // =========================================================================
  // Phase 9 (v0.9.0): Text/Lettering, Auto-Satin, Variable Angles,
  // Fabric Presets, Multi-Brand Thread Charts & Colorways
  // =========================================================================

  // Text / Lettering Tool (T)
  String get toolText => isEs ? 'Texto / Letras (T)' : 'Text / Lettering (T)';
  String get toolTextTooltip => isEs
      ? 'Texto / Letras (T): haz clic en el lienzo para insertar texto recto o en arco.'
      : 'Text / Lettering (T): click the canvas to insert straight or curved arc text.';
  String get textToolHudHint => isEs
      ? 'Texto (T): haz clic en el bastidor para colocar letras'
      : 'Text (T): click on the hoop to place lettering';
  String get insertTextButton => isEs ? 'Insertar texto...' : 'Insert Text...';
  String get textComposerTitle =>
      isEs ? 'Insertar texto / letras' : 'Insert Text / Lettering';
  String get textSectionHeader =>
      isEs ? 'Texto / Letras' : 'Text / Lettering';
  String get textInputLabel => isEs ? 'Texto' : 'Text';
  String get textInputHint =>
      isEs ? 'Escribe tu texto aquí...' : 'Type your text here...';
  String get textFontStyleLabel => isEs ? 'Estilo' : 'Font Style';
  String get textFontBlockSans => isEs ? 'Palo Seco' : 'Block Sans';
  String get textFontBlockBold => isEs ? 'Negrita' : 'Block Bold';
  String get textFontSerif => isEs ? 'Clásica' : 'Serif';
  String get textSizeMmLabel => isEs ? 'Tamaño' : 'Font Size';
  String get textLetterSpacingLabel =>
      isEs ? 'Espaciado' : 'Letter Spacing';
  String get textAlignmentLabel => isEs ? 'Alineación' : 'Alignment';
  String get textAlignLeft => isEs ? 'Izq.' : 'Left';
  String get textAlignCenter => isEs ? 'Centro' : 'Center';
  String get textAlignRight => isEs ? 'Der.' : 'Right';
  String get textArcAngleLabel => isEs ? 'Ángulo de arco' : 'Arc Angle';
  String get textArcAngleTooltip => isEs
      ? 'Curva el texto sobre un arco circular (+ arco arriba, − arco abajo, 0° recto).'
      : 'Curves lettering along a circular arc (+ arch up, − arch down, 0° straight).';
  String get textArcRadiusLabel => isEs ? 'Radio de arco' : 'Arc Radius';
  String get textStraightButton => isEs ? 'Recto' : 'Straight';
  String get textConvertToPaths =>
      isEs ? 'Convertir a trazos editables' : 'Convert to Editable Paths';
  String get textConvertToPathsTooltip => isEs
      ? 'Congela los glifos como polígonos vectoriales editables (pierde edición de texto).'
      : 'Converts glyphs into editable vector polygons (detaches editable text metadata).';
  String get textConvertedMessage => isEs
      ? 'Texto convertido a trazos vectoriales editables.'
      : 'Text converted to editable vector paths.';
  String get textInsertConfirm => isEs ? 'Insertar' : 'Insert';
  String get textApplyChanges => isEs ? 'Aplicar' : 'Apply';

  // Satin Auto-Conversion & Variable Stitch Angles
  String get convertToSatinButton =>
      isEs ? 'Convertir a Columna Satín' : 'Convert to Satin Column';
  String get convertToSatinTooltip => isEs
      ? 'Convierte contornos o trazos finos en Columnas Satín con rieles paralelos y esquinas biseladas.'
      : 'Converts thin closed outlines or strokes into two-rail Satin Columns with smooth mitered corners.';
  String get convertToSatinSuccess => isEs
      ? 'Convertido a Columna Satín con rieles y guías.'
      : 'Converted to Satin Column with parallel rails and rungs.';
  String get convertToSatinFailed => isEs
      ? 'No se pudo convertir la selección a Columna Satín.'
      : 'Could not convert selection to a Satin Column.';
  String get menuConvertToSatin =>
      isEs ? 'Convertir a Columna Satín' : 'Convert to Satin Column';
  String get spreadAnglesButton =>
      isEs ? 'Variar ángulos' : 'Spread Angles';
  String get spreadAnglesTooltip => isEs
      ? 'Distribuye ángulos de puntada distintos entre los objetos seleccionados para reducir el fruncido.'
      : 'Assigns distinct stitch angles across selected objects to reduce fabric pull.';
  String get menuSpreadAngles =>
      isEs ? 'Variar ángulos' : 'Spread Angles';
  String get addSatinRungButton =>
      isEs ? 'Agregar guía de ángulo' : 'Add Angle Rung';
  String get addSatinRungTooltip => isEs
      ? 'Inserta un peldaño transversal en el punto medio del riel más largo para editar la dirección en Nodos (N).'
      : 'Inserts a cross-rung at the midpoint of the longest rail segment to fine-tune stitch direction in Node Edit (N).';
  String get stitchAngleDialTooltip => isEs
      ? 'Arrastra el dial o el tirador en el lienzo para ajustar el ángulo con precisión de 1°.'
      : 'Drag the dial or canvas direction handle to adjust stitch angle smoothly at 1° precision.';

  // Fabric Auto-Underlay Presets
  String get fabricPresetHeader =>
      isEs ? 'Preajuste de tela' : 'Fabric Preset';
  String get menuFabricPresetsSubmenu =>
      isEs ? 'Preajustes de tela' : 'Fabric Presets';
  String get fabricPresetNote => isEs
      ? 'Aplica base (underlay), compensación de tire y densidad recomendadas; puedes ajustar cada control abajo.'
      : 'Applies recommended underlay, pull compensation, and density; individual sliders remain editable below.';
  String fabricPresetLabel(String id) => switch (id) {
        'cotton' => isEs ? 'Algodón' : 'Cotton',
        'pique' => isEs ? 'Piqué / Polo' : 'Piqué / Polo',
        'fleece' => isEs ? 'Polar / Fleece' : 'Fleece',
        'cap' => isEs ? 'Gorra' : 'Cap',
        'knit' => isEs ? 'Punto / Jersey' : 'Knit / Jersey',
        _ => id,
      };
  String fabricPresetTooltip(String id) => switch (id) {
        'cotton' => isEs
            ? 'Algodón tejido: base Edge-Run ligera, compensación 0.20 mm, densidad 0.42 mm.'
            : 'Woven cotton: light Edge-Run underlay, 0.20 mm pull comp, 0.42 mm spacing.',
        'pique' => isEs
            ? 'Piqué / Polo: base Edge-Run + Tatami / Zigzag, compensación 0.35 mm, densidad 0.38 mm.'
            : 'Piqué / Polo: Edge-Run + Tatami / Zigzag underlay, 0.35 mm pull comp, 0.38 mm spacing.',
        'fleece' => isEs
            ? 'Polar / Sudadera: doble base densa contra pelo alto, compensación 0.45 mm, densidad 0.36 mm.'
            : 'Fleece / Hoodie: heavy dual underlay for lofty pile, 0.45 mm pull comp, 0.36 mm spacing.',
        'cap' => isEs
            ? 'Gorra estructurada: base completa Center + Contour + Zigzag, compensación 0.40 mm, densidad 0.38 mm.'
            : 'Structured cap: full Center + Contour + Zigzag stabilization, 0.40 mm pull comp, 0.38 mm spacing.',
        'knit' => isEs
            ? 'Punto / Jersey elástico: base suave abierta, compensación 0.40 mm, densidad 0.44 mm.'
            : 'Stretch knit / jersey: soft open underlay to prevent puckering, 0.40 mm pull comp, 0.44 mm spacing.',
        _ => id,
      };
  String fabricPresetAppliedMessage(String label) => isEs
      ? 'Preajuste de tela aplicado: $label'
      : 'Fabric preset applied: $label';

  // Multi-Brand Thread Charts & Colorways
  String get threadChartHeader =>
      isEs ? 'Carta de hilos y Colorways' : 'Thread Charts & Colorways';
  String get threadBrandLabel => isEs ? 'Carta de hilos' : 'Thread Chart';
  String get threadBrandBrother => 'Brother (64)';
  String get threadBrandMadeira => 'Madeira Polyneon';
  String get threadBrandIsacord => 'Isacord 40';
  String get threadSearchHint =>
      isEs ? 'Buscar por código o nombre...' : 'Search by code or name...';
  String get threadConvertPaletteAction =>
      isEs ? 'Convertir paleta del diseño' : 'Convert Design Palette';
  String get threadConvertPaletteTooltip => isEs
      ? 'Reasigna todos los hilos del diseño al color más cercano de la marca seleccionada.'
      : 'Remaps all design threads to the closest matching spool in the selected brand.';
  String get threadNoMatches =>
      isEs ? 'Sin coincidencias en esta carta.' : 'No matching threads in this chart.';
  String get threadPickerTitle =>
      isEs ? 'Elegir hilo de bordar' : 'Pick Embroidery Thread';
  String get threadPesFallbackNote => isEs
      ? 'Al exportar .PES se asigna automáticamente el índice Brother 64 más cercano.'
      : 'Exporting .PES automatically maps to the nearest Brother 64 palette index.';

  String get colorwaysHeader => 'Colorways';
  String get saveColorwayButton =>
      isEs ? 'Guardar Colorway' : 'Save Colorway';
  String get saveColorwayDialogTitle =>
      isEs ? 'Guardar nuevo Colorway' : 'Save New Colorway';
  String get colorwayNameHint =>
      isEs ? 'Ej. Prenda clara, Equipo Rojo' : 'e.g. Light Garment, Team Red';
  String get colorwayOriginalName => 'Original';
  String get colorwayLightGarment =>
      isEs ? 'Prenda clara' : 'Light Garment';
  String get colorwayDarkGarment =>
      isEs ? 'Prenda oscura' : 'Dark Garment';
  String get colorwayLightGarmentTooltip => isEs
      ? 'Crea/aplica una variante optimizada para tela clara.'
      : 'Creates/applies a colorway optimized for light fabric.';
  String get colorwayDarkGarmentTooltip => isEs
      ? 'Crea/aplica una variante que aclara hilos oscuros para destacar en tela oscura.'
      : 'Creates/applies a colorway that lightens dark threads to pop on dark fabric.';
  String get colorwayDeleteTooltip =>
      isEs ? 'Eliminar colorway' : 'Delete colorway';
  String get colorwayEmptyHint => isEs
      ? 'Guarda variantes de color sin duplicar el archivo.'
      : 'Save alternate color palettes without duplicating the file.';
  String colorwayAppliedMessage(String name) => isEs
      ? 'Colorway aplicado: $name'
      : 'Colorway applied: $name';

  // =========================================================================
  // Phase 10A (v0.10.0): Eyedropper (I) & Offset Path
  // =========================================================================

  String get toolEyedropper =>
      isEs ? 'Cuentagotas (I)' : 'Eyedropper (I)';
  String get toolEyedropperTooltip => isEs
      ? 'Cuentagotas (I): copia relleno, trazo y propiedades de puntada de cualquier objeto al hacer clic.'
      : 'Eyedropper (I): sample fill, stroke, and stitch properties from any object on click.';
  String get eyedropperHudHint => isEs
      ? 'Cuentagotas (I): haz clic en un objeto para copiar su color y puntada'
      : 'Eyedropper (I): click any object to sample its color and stitch style';
  String eyedropperSampledMessage(String colorLabel, int appliedCount) => isEs
      ? (appliedCount > 0
          ? 'Estilo copiado ($colorLabel) y aplicado a $appliedCount objeto(s).'
          : 'Estilo guardado ($colorLabel) para la próxima forma.')
      : (appliedCount > 0
          ? 'Sampled ($colorLabel) and applied to $appliedCount object(s).'
          : 'Sampled ($colorLabel) for the next drawn shape.');
  String get eyedropperNextDrawNote =>
      isEs ? 'Activo para nuevas formas' : 'Active for next shape';

  String get menuOffsetPath =>
      isEs ? 'Desplazar trazado...' : 'Offset Path...';
  String get menuOffsetPathTooltip => isEs
      ? 'Expande hacia afuera (+) o contrae hacia adentro (−) el contorno seleccionado en milímetros.'
      : 'Expands outward (+) or insets inward (−) the selected contour in millimeters.';
  String get offsetPathHeader =>
      isEs ? 'Desplazar trazado (mm)' : 'Offset Path (mm)';
  String get offsetDistanceLabel => isEs ? 'Distancia' : 'Distance';
  String get offsetDistanceTooltip => isEs
      ? 'Valor positivo expande hacia afuera; valor negativo contrae hacia adentro.'
      : 'Positive expands outward; negative insets inward.';
  String get offsetKeepOriginalLabel =>
      isEs ? 'Conservar original' : 'Keep original';
  String get offsetReplaceOriginalLabel =>
      isEs ? 'Reemplazar original' : 'Replace original';
  String get offsetPathApplyAction =>
      isEs ? 'Aplicar desplazamiento' : 'Apply Offset';
  String get offsetPathDialogTitle =>
      isEs ? 'Desplazar trazado (Offset Path)' : 'Offset Path';
  String offsetPathSuccessMessage(int count) => isEs
      ? (count == 1
          ? 'Se generó 1 contorno desplazado.'
          : 'Se generaron $count contornos desplazados.')
      : (count == 1
          ? 'Created 1 offset path.'
          : 'Created $count offset paths.');
  String get offsetPathEmptyMessage => isEs
      ? 'El desplazamiento produjo un resultado vacío (intenta una distancia menor).'
      : 'Offset produced an empty result (try a smaller inset distance).';

  // Knife / Scissors (K)
  String get toolKnife =>
      isEs ? 'Cuchilla / Tijeras (K)' : 'Knife / Scissors (K)';
  String get toolKnifeTooltip => isEs
      ? 'Cuchilla / Tijeras (K): arrastra una línea recta para cortar trazos abiertos o cerrados en objetos separados (Shift = 45°).'
      : 'Knife / Scissors (K): drag a straight line to cut open or closed paths into separate objects (Shift = 45°).';
  String get knifeHudHint => isEs
      ? 'Cuchilla (K): arrastra una línea sobre el objeto para cortarlo (Shift = 45°)'
      : 'Knife (K): drag a line across a path to slice it (Shift = 45°)';
  String knifeCutSuccessMessage(int pieces) => isEs
      ? 'Corte completado: $pieces piezas editables.'
      : 'Slice complete: $pieces editable pieces.';
  String get knifeCutNoHitMessage => isEs
      ? 'La línea de corte no dividió ningún objeto.'
      : 'Cut line did not divide any object.';

  // Production Worksheet Export (HTML / PDF-ready)
  String get exportWorksheetLabel => isEs
      ? 'Hoja de producción (.HTML / PDF)'
      : 'Production Worksheet (.HTML / PDF)';
  String get exportWorksheetTooltip => isEs
      ? 'Genera una hoja de producción imprimible con vista SVG, estadísticas, tiempo estimado y tabla de hilos.'
      : 'Generates a printable production worksheet with SVG preview, stats, run time estimate, and thread sequence table.';
  String get exportWorksheetDialogTitle => isEs
      ? 'Exportar hoja de producción imprimible (.HTML)'
      : 'Export Printable Production Worksheet (.HTML)';
  String get worksheetTitle =>
      isEs ? 'Hoja de Producción de Bordado' : 'Embroidery Production Worksheet';
  String get worksheetPrintButton =>
      isEs ? 'Imprimir / Guardar PDF' : 'Print / Save as PDF';
  String get worksheetFileLabel => isEs ? 'Archivo' : 'File';
  String get worksheetDimensionsLabel =>
      isEs ? 'Dimensiones' : 'Dimensions';
  String get worksheetHoopLabel => isEs ? 'Bastidor' : 'Hoop Preset';
  String get worksheetTotalStitchesLabel =>
      isEs ? 'Puntadas totales' : 'Total Stitches';
  String get worksheetJumpsTrimsLabel =>
      isEs ? 'Saltos / Cortes' : 'Jumps / Trims';
  String get worksheetEstTimeLabel =>
      isEs ? 'Tiempo estimado' : 'Est. Run Time';
  String get worksheetColorStopsLabel =>
      isEs ? 'Paradas de color' : 'Color Stops';
  String get worksheetSequenceTitle =>
      isEs ? 'Secuencia de colores de hilo' : 'Thread Color Sequence';
  String get worksheetColStop => '#';
  String get worksheetColSwatch => isEs ? 'Color' : 'Swatch';
  String get worksheetColBrand => isEs ? 'Marca' : 'Brand';
  String get worksheetColCode => isEs ? 'Código' : 'Code';
  String get worksheetColName => isEs ? 'Nombre del hilo' : 'Thread Name';
  String get worksheetColStitches => isEs ? 'Puntadas' : 'Stitches';
  String get worksheetGeneratedFooter =>
      isEs ? 'Generado offline por Open Stitch Studio' : 'Generated offline by Open Stitch Studio';
  String worksheetAtSpmNote(int spm) => isEs
      ? 'Estimado a $spm PPM'
      : 'Estimated at $spm SPM';

  // Custom Machine Hoop Manager
  String get customHoopsTitle =>
      isEs ? 'Bastidores personalizados' : 'Custom Hoops';
  String get customHoopsEmptyHint => isEs
      ? 'Aún no hay bastidores guardados. Agrega uno con tu tamaño exacto (40–360 mm).'
      : 'No saved custom hoops yet. Add one with your exact size (40–360 mm).';
  String get addCustomHoopButton =>
      isEs ? 'Agregar bastidor' : 'Add Hoop';
  String get editCustomHoopTooltip =>
      isEs ? 'Editar bastidor personalizado' : 'Edit custom hoop';
  String get deleteCustomHoopTooltip =>
      isEs ? 'Eliminar bastidor personalizado' : 'Delete custom hoop';
  String get customHoopDialogAddTitle =>
      isEs ? 'Nuevo bastidor personalizado' : 'New Custom Hoop';
  String get customHoopDialogEditTitle =>
      isEs ? 'Editar bastidor personalizado' : 'Edit Custom Hoop';
  String get customHoopNameLabel =>
      isEs ? 'Nombre del bastidor' : 'Hoop Name';
  String get customHoopNameHint =>
      isEs ? 'Ej. Gorra Pro, Bolsillo' : 'e.g. Cap Pro, Pocket';
  String get customHoopWidthMmLabel =>
      isEs ? 'Ancho (mm)' : 'Width (mm)';
  String get customHoopHeightMmLabel =>
      isEs ? 'Alto (mm)' : 'Height (mm)';
  String get customHoopValidationError => isEs
      ? 'Ingresa un nombre y medidas entre 40 y 360 mm.'
      : 'Enter a name and dimensions between 40 and 360 mm.';
  String get customHoopDeleteConfirmTitle =>
      isEs ? 'Eliminar bastidor' : 'Delete Hoop';
  String customHoopDeleteConfirmBody(String name) => isEs
      ? '¿Eliminar el bastidor personalizado "$name"?'
      : 'Delete the custom hoop "$name"?';

  // =========================================================================
  // Phase 10B Batch 1: Clipboard, Select Same, Arrange, Distribute, Shear,
  // Transform Again, Pencil, Path Eraser, Expand Stroke, Extended Booleans,
  // Node Join/Break, Corner Radius & Line Primitive
  // =========================================================================

  // Clipboard & Select Same
  String get menuCut => isEs ? 'Cortar' : 'Cut';
  String get menuCutTooltip => isEs
      ? 'Corta los objetos seleccionados al portapapeles interno (Ctrl+X).'
      : 'Cuts selected objects to the internal clipboard (Ctrl+X).';
  String get menuCopy => isEs ? 'Copiar' : 'Copy';
  String get menuCopyTooltip => isEs
      ? 'Copia los objetos seleccionados al portapapeles interno (Ctrl+C).'
      : 'Copies selected objects to the internal clipboard (Ctrl+C).';
  String get menuPaste => isEs ? 'Pegar' : 'Paste';
  String get menuPasteTooltip => isEs
      ? 'Pega los objetos del portapapeles con desplazamiento +3 mm (Ctrl+V).'
      : 'Pastes clipboard objects offset by +3 mm (Ctrl+V).';
  String get menuPasteInPlace =>
      isEs ? 'Pegar en el mismo lugar' : 'Paste in Place';
  String get menuPasteInPlaceTooltip => isEs
      ? 'Pega los objetos del portapapeles en su posición exacta (Ctrl+Shift+V).'
      : 'Pastes clipboard objects at their exact position (Ctrl+Shift+V).';
  String get menuSelectSameSubmenu =>
      isEs ? 'Seleccionar similar' : 'Select Same';
  String get menuSelectSameColor =>
      isEs ? 'Mismo color' : 'Same Color';
  String get menuSelectSameColorTooltip => isEs
      ? 'Selecciona todos los objetos activos con el mismo color de hilo.'
      : 'Selects all active objects sharing the same thread color.';
  String get menuSelectSameStitchType =>
      isEs ? 'Mismo tipo de puntada' : 'Same Stitch Type';
  String get menuSelectSameStitchTypeTooltip => isEs
      ? 'Selecciona todos los objetos activos con el mismo tipo de puntada.'
      : 'Selects all active objects sharing the same stitch type.';

  // Arrange (Z-Order)
  String get menuArrangeSubmenu => isEs ? 'Ordenar' : 'Arrange';
  String get menuBringToFront =>
      isEs ? 'Traer al frente' : 'Bring to Front';
  String get menuBringToFrontTooltip => isEs
      ? 'Envía los objetos seleccionados al frente de la secuencia (Ctrl+Shift+]).'
      : 'Moves selected objects to the top/front of the sequence (Ctrl+Shift+]).';
  String get menuBringForward =>
      isEs ? 'Traer adelante' : 'Bring Forward';
  String get menuBringForwardTooltip => isEs
      ? 'Avanza los objetos seleccionados un nivel hacia el frente (Ctrl+]).'
      : 'Moves selected objects forward one layer (Ctrl+]).';
  String get menuSendBackward =>
      isEs ? 'Enviar atrás' : 'Send Backward';
  String get menuSendBackwardTooltip => isEs
      ? 'Retrocede los objetos seleccionados un nivel hacia el fondo (Ctrl+[).'
      : 'Moves selected objects backward one layer (Ctrl+[).';
  String get menuSendToBack =>
      isEs ? 'Enviar al fondo' : 'Send to Back';
  String get menuSendToBackTooltip => isEs
      ? 'Envía los objetos seleccionados al fondo de la secuencia (Ctrl+Shift+[).'
      : 'Moves selected objects to the bottom/back of the sequence (Ctrl+Shift+[).';

  // Distribute
  String get menuDistributeSubmenu => isEs ? 'Distribuir' : 'Distribute';
  String get distributeHCenters =>
      isEs ? 'Centros horizontales' : 'Horizontal Centers';
  String get distributeHCentersTooltip => isEs
      ? 'Distribuye los centros horizontalmente de forma uniforme (3+ objetos).'
      : 'Evenly distributes horizontal centers (3+ objects).';
  String get distributeHSpacing =>
      isEs ? 'Espaciado horizontal' : 'Horizontal Spacing';
  String get distributeHSpacingTooltip => isEs
      ? 'Iguala el espacio libre horizontal entre objetos (3+ objetos).'
      : 'Equalizes horizontal gaps between objects (3+ objects).';
  String get distributeVCenters =>
      isEs ? 'Centros verticales' : 'Vertical Centers';
  String get distributeVCentersTooltip => isEs
      ? 'Distribuye los centros verticalmente de forma uniforme (3+ objetos).'
      : 'Evenly distributes vertical centers (3+ objects).';
  String get distributeVSpacing =>
      isEs ? 'Espaciado vertical' : 'Vertical Spacing';
  String get distributeVSpacingTooltip => isEs
      ? 'Iguala el espacio libre vertical entre objetos (3+ objetos).'
      : 'Equalizes vertical gaps between objects (3+ objects).';

  // Shear / Skew & Transform Again
  String get shearSkewHeader => isEs ? 'Inclinar / Sesgar' : 'Shear / Skew';
  String get shearXLabel => isEs ? 'Sesgo X' : 'Skew X';
  String get shearYLabel => isEs ? 'Sesgo Y' : 'Skew Y';
  String get shearApplyAction => isEs ? 'Aplicar sesgo' : 'Apply Skew';
  String get menuTransformAgain =>
      isEs ? 'Repetir transformación' : 'Transform Again';
  String get menuTransformAgainTooltip => isEs
      ? 'Repite el último movimiento, escala, rotación, sesgo o duplicado (Ctrl+Alt+D).'
      : 'Repeats the last translate, scale, rotate, shear, or duplicate transform (Ctrl+Alt+D).';

  // Pencil / Freehand, Path Eraser & Expand Stroke
  String get toolPencil => isEs ? 'Lápiz libre (D)' : 'Pencil / Freehand (D)';
  String get toolPencilTooltip => isEs
      ? 'Lápiz libre (D): dibuja trazos a mano alzada suavizados con RDP en rutas editables.'
      : 'Pencil / Freehand (D): draw RDP-smoothed freehand strokes into editable paths.';
  String get pencilHudHint => isEs
      ? 'Lápiz (D): arrastra para dibujar · vuelve al inicio para cerrar'
      : 'Pencil (D): drag to draw · return to start to close';
  String get pencilSmoothLabel => isEs ? 'Suavizado' : 'Smooth';

  String get toolPathEraser =>
      isEs ? 'Borrador de trazo (X)' : 'Path Eraser (X)';
  String get toolPathEraserTooltip => isEs
      ? 'Borrador de trazo (X): recorta o divide segmentos a lo largo del pincel.'
      : 'Path Eraser (X): carves or erases sub-segments along the dragged brush.';
  String get pathEraserHudHint => isEs
      ? 'Borrador de trazo (X): arrastra sobre el objeto para recortarlo'
      : 'Path Eraser (X): drag across paths to carve segments';
  String get pathEraserRadiusLabel => isEs ? 'Radio' : 'Radius';
  String pathEraserSuccessMessage(int count) => isEs
      ? 'Trazo recortado en $count objeto(s).'
      : 'Carved segments on $count object(s).';
  String get pathEraserNoHitMessage => isEs
      ? 'El borrador de trazo no tocó ningún segmento.'
      : 'Path eraser did not touch any segments.';

  String get menuExpandStroke =>
      isEs ? 'Expandir trazo' : 'Expand Stroke';
  String get menuExpandStrokeTooltip => isEs
      ? 'Convierte trazos vectoriales en polígonos rellenos cerrados (Outline).'
      : 'Converts vector strokes into closed filled outline polygons.';
  String expandStrokeSuccessMessage(int count) => isEs
      ? 'Se expandió el trazo en $count objeto(s).'
      : 'Expanded stroke on $count object(s).';
  String get expandStrokeEmptyMessage => isEs
      ? 'Selecciona un objeto con trazo o ruta abierta para expandir.'
      : 'Select an object with a stroke or open path to expand.';

  // Extended Boolean & Pathfinder Operations
  String get booleanExclude => isEs ? 'Excluir (XOR)' : 'Exclude (XOR)';
  String get booleanExcludeTooltip => isEs
      ? 'Mantiene solo las zonas que no se superponen entre las formas seleccionadas.'
      : 'Keeps only non-overlapping regions between the selected shapes.';
  String get pathfinderDivide => isEs ? 'Dividir' : 'Divide';
  String get pathfinderDivideTooltip => isEs
      ? 'Divide todas las intersecciones superpuestas en piezas independientes sin solape.'
      : 'Splits all overlapping intersections into independent non-overlapping pieces.';
  String get pathfinderTrim => isEs ? 'Recortar (Trim)' : 'Trim';
  String get pathfinderTrimTooltip => isEs
      ? 'Recorta las partes ocultas debajo de objetos superiores eliminando solapamientos.'
      : 'Subtracts upper occluding shapes from lower shapes to eliminate hidden overlap.';
  String get pathfinderMerge => isEs ? 'Combinar (Merge)' : 'Merge';
  String get pathfinderMergeTooltip => isEs
      ? 'Recorta solapamientos ocultos y une las formas del mismo color.'
      : 'Trims hidden overlap and merges shapes sharing the same color.';

  // Node Edit Join / Break, Corner Radius & Line Primitive
  String get nodeBreakAction => isEs ? 'Cortar nodo' : 'Break';
  String get nodeBreakMenuItem =>
      isEs ? 'Cortar trazado en nodo' : 'Break Path at Node';
  String get nodeJoinAction => isEs ? 'Unir' : 'Join';
  String get nodeJoinTooltip => isEs
      ? 'Cierra una ruta abierta o une los extremos más cercanos de 2 rutas abiertas (Ctrl+J).'
      : 'Closes a single open path or joins the closest endpoints of 2 open paths (Ctrl+J).';
  String get rectCornerRadiusLabel => isEs ? 'Radio de esquina' : 'Corner Radius';
  String get rectCornerRadiusTooltip => isEs
      ? 'Redondea las 4 esquinas del rectángulo en milímetros.'
      : 'Rounds the 4 corners of the rectangle in millimeters.';
  String get toolLine => isEs ? 'Línea (L)' : 'Line (L)';
  String get toolLineTooltip => isEs
      ? 'Línea recta (L): arrastra para dibujar un trazo recto (Shift = 45°).'
      : 'Line (L): drag to draw a straight stroke (Shift = 45°).';
  String get shapeHintLine => isEs
      ? 'Línea (L): arrastra para trazar (Shift = 45°)'
      : 'Line (L): drag to draw (Shift = 45°)';

  // =========================================================================
  // Phase 10B Batch 2 — Group 1: Appearance & Color Parity
  // =========================================================================

  String get threadBrandRobisonAnton => 'Robison-Anton';
  String get threadBrandSulky => 'Sulky 40';
  String get threadBrandDmc => 'DMC';
  String get threadDeltaENote => isEs
      ? 'Coincidencia perceptual CIELAB ΔE00'
      : 'Perceptual CIELAB ΔE00 matching';

  // Stroke Cap / Join / Align / Dash
  String get strokeCapLabel => isEs ? 'Extremo' : 'Cap';
  String get strokeCapButt => isEs ? 'Recto' : 'Butt';
  String get strokeCapRound => isEs ? 'Redondo' : 'Round';
  String get strokeCapSquare => isEs ? 'Cuadrado' : 'Square';
  String get strokeJoinLabel => isEs ? 'Unión' : 'Join';
  String get strokeJoinMiter => isEs ? 'Inglete' : 'Miter';
  String get strokeJoinRound => isEs ? 'Redonda' : 'Round';
  String get strokeJoinBevel => isEs ? 'Bisel' : 'Bevel';
  String get strokeAlignLabel => isEs ? 'Alineación' : 'Align';
  String get strokeAlignCenter => isEs ? 'Centro' : 'Center';
  String get strokeAlignInside => isEs ? 'Interior' : 'Inside';
  String get strokeAlignOutside => isEs ? 'Exterior' : 'Outside';
  String get strokeDashLabel => isEs ? 'Guiones' : 'Dash';
  String get strokeDashSolid => isEs ? 'Sólido' : 'Solid';
  String get strokeDashDashed => isEs ? 'Discontinuo' : 'Dashed';
  String get strokeDashDotted => isEs ? 'Punteado' : 'Dotted';
  String get strokeDashDashDot => isEs ? 'Raya-Punto' : 'Dash-Dot';

  // Opacity & Blend Mode
  String get opacityLabel => isEs ? 'Opacidad' : 'Opacity';
  String get blendModeLabel => isEs ? 'Fusión' : 'Blend';
  String blendModeName(String id) => switch (id) {
        'multiply' => isEs ? 'Multiplicar' : 'Multiply',
        'screen' => isEs ? 'Trama' : 'Screen',
        'overlay' => isEs ? 'Superponer' : 'Overlay',
        'darken' => isEs ? 'Oscurecer' : 'Darken',
        'lighten' => isEs ? 'Aclarar' : 'Lighten',
        'difference' => isEs ? 'Diferencia' : 'Difference',
        _ => 'Normal',
      };

  // Gradients
  String get gradientHeader => isEs ? 'Degradado' : 'Gradient';
  String get gradientEnableLabel =>
      isEs ? 'Usar degradado' : 'Use Gradient';
  String get gradientLinear => isEs ? 'Lineal' : 'Linear';
  String get gradientRadial => isEs ? 'Radial' : 'Radial';
  String get gradientAngleLabel => isEs ? 'Ángulo' : 'Angle';
  String get gradientRadiusLabel => isEs ? 'Radio' : 'Radius';
  String get gradientStopsLabel => isEs ? 'Paradas' : 'Stops';
  String get gradientAddStop => isEs ? '+ Parada' : '+ Stop';
  String get gradientQuantizeButton =>
      isEs ? 'Cuantizar a puntadas' : 'Quantize for Stitches';

  // Appearance Stack
  String get appearanceStackHeader =>
      isEs ? 'Pila de apariencia' : 'Appearance Stack';
  String get appearanceAddFill => isEs ? '+ Relleno' : '+ Fill';
  String get appearanceAddStroke => isEs ? '+ Trazo' : '+ Stroke';
  String get appearanceStackEmptyHint => isEs
      ? 'Agrega rellenos o trazos extra para apilar estilos por objeto.'
      : 'Add extra fills or strokes to stack multiple styles per object.';

  // Document & Global Linked Swatches + .GPL / .ASE
  String get documentSwatchesHeader =>
      isEs ? 'Muestras del documento' : 'Document Swatches';
  String get addSwatchButton => isEs ? '+ Muestra' : '+ Swatch';
  String get swatchGlobalBadge => isEs ? 'Global' : 'Global';
  String get swatchNameLabel => isEs ? 'Nombre' : 'Name';
  String get swatchGlobalToggle =>
      isEs ? 'Vincular globalmente (actualiza objetos enlazados)' : 'Global link (updates linked objects)';
  String get importPaletteButton =>
      isEs ? 'Importar .GPL/.ASE' : 'Import .GPL/.ASE';
  String get exportGplButton => '.GPL';
  String get exportAseButton => '.ASE';
  String get swatchesEmptyHint => isEs
      ? 'Crea muestras globales o importa paletas .GPL / .ASE.'
      : 'Create global swatches or import .GPL / .ASE palettes.';
  String paletteImportedMessage(int count) => isEs
      ? 'Se importaron $count muestras de paleta.'
      : 'Imported $count palette swatches.';
  String get paletteExportedMessage => isEs
      ? 'Paleta exportada correctamente.'
      : 'Palette exported successfully.';

  // =========================================================================
  // Phase 10B Batch 2 — Group 2: Organization, Canvas & Navigation Parity
  // =========================================================================

  // Nested Layers & Isolation Mode
  String get layersAddButton => isEs ? '+ Capa' : '+ Layer';
  String get layersAddSublayerButton => isEs ? '+ Subcapa' : '+ Sublayer';
  String get layersRenameTooltip => isEs ? 'Renombrar capa' : 'Rename layer';
  String get layersIsolateTooltip =>
      isEs ? 'Aislar capa / grupo (doble clic)' : 'Isolate layer / group (double-click)';
  String get isolationExitButton => isEs ? 'Salir de aislamiento' : 'Exit Isolation';
  String isolationBreadcrumb(String label) =>
      isEs ? 'Aislado: $label' : 'Isolated: $label';
  String get layersDefaultName => isEs ? 'Capa' : 'Layer';

  // Artboards / Multi-Hoop Docs
  String get artboardsHeader => isEs ? 'Mesas / Bastidores' : 'Artboards / Hoops';
  String get addArtboardButton => isEs ? '+ Mesa' : '+ Artboard';
  String get artboardEmptyHint => isEs
      ? 'Usa un bastidor único o agrega múltiples mesas para diseños multi-bastidor.'
      : 'Single hoop active. Add artboards for multi-hoop documents.';
  String get exportActiveArtboardSvg =>
      isEs ? 'Exportar mesa activa (.SVG)' : 'Export Active Artboard (.SVG)';

  // Numeric per-object X/Y/W/H
  String get numericBoundsHeader =>
      isEs ? 'Posición y tamaño (mm)' : 'Position & Size (mm)';

  // Snap-to-Segment / Intersection & Ruler Guides
  String get menuSnapToSegments =>
      isEs ? 'Ajustar a segmentos / intersecciones' : 'Snap to Segment / Intersection';
  String get menuSnapToSegmentsTooltip => isEs
      ? 'Ajusta el cursor a puntos medios e intersecciones entre trazos.'
      : 'Snaps cursor to segment midpoints and path intersections.';
  String get menuLockGuides => isEs ? 'Bloquear guías' : 'Lock Guides';
  String get menuClearGuides => isEs ? 'Borrar guías' : 'Clear Guides';
  String get menuAddGuideH => isEs ? 'Agregar guía horizontal' : 'Add Horizontal Guide';
  String get menuAddGuideV => isEs ? 'Agregar guía vertical' : 'Add Vertical Guide';

  // Navigator Minimap & Wireframe Mode (Ctrl+Y)
  String get menuWireframeMode =>
      isEs ? 'Modo esquema / alambre' : 'Wireframe / Outline Mode';
  String get menuWireframeModeTooltip => isEs
      ? 'Alterna la vista de contornos puros sin rellenos ni puntadas (Ctrl+Y).'
      : 'Toggles pure outline wireframe view without fills or stitches (Ctrl+Y).';
  String get wireframeBadge => isEs ? 'Esquema (Ctrl+Y)' : 'Wireframe (Ctrl+Y)';
  String get menuNavigatorMinimap =>
      isEs ? 'Minimapa navegador' : 'Navigator Minimap';
  String get menuNavigatorMinimapTooltip => isEs
      ? 'Muestra un mapa flotante para desplazarse rápidamente por el lienzo.'
      : 'Shows a floating overview map for fast canvas navigation.';

  // Workspace Layout Presets & Floating Palettes
  String get menuWorkspacePresets =>
      isEs ? 'Espacios de trabajo' : 'Workspace Presets';
  String get menuFloatSequence =>
      isEs ? 'Flotar panel Secuencia' : 'Float Sequence Panel';
  String get menuFloatProperties =>
      isEs ? 'Flotar panel Propiedades' : 'Float Properties Panel';
  String get menuSaveWorkspacePreset =>
      isEs ? 'Guardar espacio actual...' : 'Save Current Workspace...';
  String get dockPanelTooltip => isEs ? 'Acoplar panel' : 'Dock panel';
  String workspacePresetLabel(String id, String fallback) => switch (id) {
        'default_studio' => isEs ? 'Estudio predeterminado' : 'Default Studio',
        'vector_illustration' =>
          isEs ? 'Ilustración vectorial' : 'Vector Illustration',
        'embroidery_digitizing' =>
          isEs ? 'Digitalización de bordado' : 'Embroidery Digitizing',
        'compact_canvas' => isEs ? 'Lienzo compacto' : 'Compact Canvas',
        _ => fallback,
      };

  // =========================================================================
  // Phase 10B Batch 2 — Group 3: Drawing, Text & Pathfinder Polish
  // =========================================================================

  // Arc & Spiral primitives
  String get toolArc => isEs ? 'Arco (A)' : 'Arc (A)';
  String get toolArcTooltip => isEs
      ? 'Arco (A): arrastra para dibujar un arco o sector circular.'
      : 'Arc (A): drag to draw an elliptical arc or pie sector.';
  String get toolSpiral => isEs ? 'Espiral (G)' : 'Spiral (G)';
  String get toolSpiralTooltip => isEs
      ? 'Espiral (G): arrastra para crear una espiral editable.'
      : 'Spiral (G): drag to draw an editable spiral stroke.';
  String get arcSweepLabel => isEs ? 'Barrido' : 'Sweep';
  String get arcPieLabel => isEs ? 'Sector cerrado' : 'Closed Pie';
  String get spiralTurnsLabel => isEs ? 'Vueltas' : 'Turns';

  // Text on arbitrary path & custom TTF/OTF font picker
  String get textOnPathLabel => isEs ? 'Texto en trazado' : 'Text on Path';
  String get textOnPathNone => isEs ? 'Ninguno (libre)' : 'None (free)';
  String get textPathOffsetLabel => isEs ? 'Desplazamiento inicial' : 'Start Offset';
  String get textPathFlipLabel => isEs ? 'Invertir lado' : 'Flip Side';
  String get textCustomFontLabel => isEs ? 'Fuente .TTF/.OTF' : 'Font .TTF/.OTF';
  String get textLoadFontButton => isEs ? 'Cargar .TTF/.OTF...' : 'Load .TTF/.OTF...';
  String get textBuiltInFontOption => isEs ? 'Integrada' : 'Built-in';
  String textFontLoadedMessage(String name) => isEs
      ? 'Fuente cargada: $name'
      : 'Loaded font: $name';
  String get textFontUnsupportedMessage => isEs
      ? 'Formato de fuente no compatible (solo TrueType glyf).'
      : 'Unsupported font table (TrueType glyf required).';

  // Pathfinder Crop, Outline & Compound Paths
  String get pathfinderCrop => isEs ? 'Recorte (Crop)' : 'Crop';
  String get pathfinderCropTooltip => isEs
      ? 'Recorta las capas inferiores usando la figura superior como máscara.'
      : 'Clips lower layers using the topmost shape as a mask.';
  String get pathfinderOutline => isEs ? 'Contorno (Outline)' : 'Outline';
  String get pathfinderOutlineTooltip => isEs
      ? 'Convierte los bordes cerrados en líneas abiertas de contorno.'
      : 'Extracts closed boundaries into open stroke outlines.';
  String get makeCompoundPath =>
      isEs ? 'Crear trazado compuesto' : 'Make Compound Path';
  String get releaseCompoundPath =>
      isEs ? 'Soltar trazado compuesto' : 'Release Compound Path';

  // =========================================================================
  // Phase 10B Batch 2 — Group 4: Shell & Export Parity
  // =========================================================================

  // Rebindable Keyboard Shortcuts Editor
  String get shortcutsEditorTitle =>
      isEs ? 'Atajos de teclado' : 'Keyboard Shortcuts';
  String get shortcutsEditorSubtitle => isEs
      ? 'Haz clic en un atajo y presiona la nueva combinación (conflictos detectados).'
      : 'Click a binding and press the new key chord (conflicts detected).';
  String get shortcutsPressKeysHint =>
      isEs ? 'Presiona tecla...' : 'Press key...';
  String get shortcutsResetDefaults =>
      isEs ? 'Restaurar predeterminados' : 'Reset Defaults';
  String get shortcutsExportProfile =>
      isEs ? 'Exportar perfil JSON' : 'Export JSON Profile';
  String get shortcutsImportProfile =>
      isEs ? 'Importar perfil JSON' : 'Import JSON Profile';
  String get shortcutsConflictWarning =>
      isEs ? 'Conflicto de atajo' : 'Shortcut conflict';

  // PNG Export
  String get exportFormatPngLabel => '.PNG (Image)';
  String get exportFormatPngTooltip => isEs
      ? 'Exporta una imagen PNG de alta resolución (transparente o fondo blanco).'
      : 'Exports a high-DPI PNG image (transparent or white background).';
  String get exportPngDialogTitle =>
      isEs ? 'Exportar imagen .PNG' : 'Export .PNG Image';
  String get exportPngTransparentBg =>
      isEs ? 'Fondo transparente' : 'Transparent Background';
  String get exportPngScaleLabel => isEs ? 'Escala / DPI' : 'Scale / DPI';
  String get exportPngRenderStitches =>
      isEs ? 'Renderizar puntadas (en vez de vectores)' : 'Render Stitches (instead of vectors)';

  // VP3 / XXX / HUS Machine Exporters
  String get exportFormatVp3Label => '.VP3 (Pfaff / Husqvarna)';
  String get exportFormatVp3Tooltip => isEs
      ? 'Exporta el diseño para máquinas Pfaff / Husqvarna Viking (.VP3).'
      : 'Exports design for Pfaff / Husqvarna Viking machines (.VP3).';
  String get exportFormatXxxLabel => '.XXX (Singer)';
  String get exportFormatXxxTooltip => isEs
      ? 'Exporta el diseño para máquinas Singer (.XXX).'
      : 'Exports design for Singer machines (.XXX).';
  String get exportFormatHusLabel => '.HUS (Husqvarna)';
  String get exportFormatHusTooltip => isEs
      ? 'Exporta el diseño para máquinas Husqvarna Viking (.HUS).'
      : 'Exports design for Husqvarna Viking machines (.HUS).';
  String get exportVp3DialogTitle => isEs
      ? 'Exportar bordado Pfaff / Husqvarna .VP3'
      : 'Export Pfaff / Husqvarna .VP3 Embroidery File';
  String get exportXxxDialogTitle => isEs
      ? 'Exportar bordado Singer .XXX'
      : 'Export Singer .XXX Embroidery File';
  String get exportHusDialogTitle => isEs
      ? 'Exportar bordado Husqvarna .HUS'
      : 'Export Husqvarna .HUS Embroidery File';
}

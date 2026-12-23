# Espada (SwiftUI)

Estudio bíblico **offline** en español para iPhone y iPad.  
Alternativa nativa y más simple a e-Sword: **un módulo activo por tipo**, toque de palabra → diccionario + léxico Strong + comentario del versículo.

## Principios

1. **Hacer esto → pasa aquello** (toque de palabra sincroniza estudio).
2. **Módulos selectivos** — catálogo completo, solo se abren los elegidos.
3. Cuatro recursos: **Biblia · Comentarios · Diccionarios · Léxicos**.
4. Strong sin memorizar códigos: use una Biblia interlineal (p. ej. iRV 1960+).

## Stack

- SwiftUI · iOS / iPadOS 27+
- [GRDB](https://github.com/groue/GRDB.swift) (SQLite solo lectura)
- [ZONOS3-Mini](https://github.com/Zyphra/ZONOS3-Mini) y [ggml](https://github.com/ggml-org/ggml) para leer en voz alta sin conexión
- Módulos e-Sword: `.bbli` `.cmti` `.dcti` `.lexi`

## Abrir en Xcode

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd ~/EspadaSwift
./EspadaVoz/fetch-runtime.sh   # una vez: prepara el motor de la voz, demasiado grande para git
xcodegen generate
open EspadaSwift.xcodeproj
```

Firma con su Team (por defecto `RV23UF9649` en `project.yml`).

## Importar módulos

1. Pestaña **Módulos** → **Importar módulos e-Sword…**
2. Elija solo los que necesite (no hace falta importar los 148 de golpe).
3. En cada pestaña, use el menú superior para **elegir un solo** módulo activo.

En el **simulador** hay un botón opcional para sembrar módulos de prueba desde  
`~/Downloads/for mac espada`.

## Escuchar

El botón del altavoz lee el capítulo en voz alta desde el versículo elegido, también con el teléfono bloqueado.
**Rodrigo** (ZONOS3-Mini) lee español y griego sin conexión (se descarga una vez, 1,1 GB). **ElevenLabs** y **Gemini** leen además
hebreo, con la clave de cada uno: envían a ese servicio el texto que se escucha y gastan el saldo de su cuenta.

## Resaltar

Mantenga pulsado un versículo para darle un color: al versículo entero o solo a las palabras que elija.

## Uso de estudio

1. Abra **Biblia** (puede ser RV1960 normal **o** interlineal).
2. Toque una palabra en español → salta a **Diccionarios**.
3. El mismo toque **resuelve Strong’s** vía la Biblia interlineal instalada (p. ej. iRV 1960+) y actualiza **Léxico** + **Comentario**.
4. El chip de contexto muestra p. ej. `«amó» → G25 ἠγάπησεν (êgapêsen)`.
5. Toque un chip `G25` en modo estudio → salta a **Léxico**.

### Strong’s desde Biblia normal (no hay que abrir el interlineal)

Usted **lee solo RV1960** en la pestaña Biblia. El interlineal (iRV 1960+) se usa **solo en segundo plano** como tabla de mapa — no se abre como texto de lectura.

Al tocar una palabra:

1. Espada lee el **mismo** versículo en el módulo mapa (iRV) en silencio.
2. Empareja la glosa española (`<blu>`) con la palabra tocada.
3. Obtiene `G####` / `H####` + griego/hebreo.
4. Busca ese código en el léxico Strong (los léxicos indexan G/H, no español).

**Requisitos (importar una vez en Módulos):** RV1960 + iRV 1960+ + léxico Strong. No cambie la Biblia de lectura al interlineal.

## Relación con otros proyectos (familia Espada)

| Platform | Where | Stack |
|----------|--------|--------|
| **macOS** | [Espada3.7 `main`](https://github.com/atrejokm301/Espada3.7) | Apple Silicon · Releases |
| **Windows** | [Espada3.7 `windows`](https://github.com/atrejokm301/Espada3.7/tree/windows) | Tauri 2 + WebView2 + e-Sword |
| **iOS / iPadOS** | [EspadaSwift](https://github.com/atrejokm301/EspadaSwift) (este repo) | SwiftUI + GRDB |
| EspadaMobile (legacy) | local | Capacitor + sql.js |
## Licencia de módulos

Los módulos e-Sword son de usted / sus licencias. Esta app es para **uso personal offline**.  
No se descifran módulos DRM (`.bblx` etc. se marcan 🔒).

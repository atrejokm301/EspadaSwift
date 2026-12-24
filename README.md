# Espada (SwiftUI)

Estudio bíblico **offline** en español para iPhone y iPad.  
Alternativa nativa y más simple a e-Sword: **un módulo activo por tipo**, toque de palabra → diccionario + léxico Strong + comentario del versículo.

## Versiones

| Versión | Rama | Qué es |
|---------|------|--------|
| **Beta 12**, «Espada Visual» | [`gemma-explicar`](https://github.com/atrejokm301/EspadaSwift/tree/gemma-explicar) | Lo más nuevo (24 de diciembre de 2026). Se instala junto a la app normal. |
| **Espada 1.0.1 (7)** | [`compartir-biblioteca`](https://github.com/atrejokm301/EspadaSwift/tree/compartir-biblioteca) | La app normal. |
| Anterior | [`main`](https://github.com/atrejokm301/EspadaSwift/tree/main) | El código de octubre de 2026, sin lo que sigue. |

Esta página describe la beta 12. Lo que la app normal todavía no tiene lleva la marca **(beta)**.

## Novedades de la beta

### Versión 12

**Diccionarios**

- «Fe», «ley», «luz», «paz», «rey» y «día» abren su artículo. En la mayoría de los diccionarios no abrían nada.
- Una forma de un verbo abre el verbo: «dijo» → DECIR, «tomó» → TOMAR, «murió» → MORIR.
- «Vino», de «venir», ya no abre el vino, ni «dan», de «dar», la tribu. «Años», «marido», «todo» y «aquí» ya no abren otra palabra.
- Se puede escribir una frase entera, como «monte de los olivos».
- Los diccionarios ordenados por números Strong, como Vine, se abren por el número de la palabra tocada.
- Si un diccionario no tiene la palabra («jardín», «garden», גַּן), abre la que usa la Reina-Valera: «Huerto».
- Un punto verde quiere decir siempre que hay un artículo.

**Léxicos y Biblias**

- En una Biblia sin números Strong (NVI, LBLA, NTV, DHH, las inglesas), Espada deduce el número, y la ficha lo dice. De 10 802 palabras de 17 Biblias se abren 8 024; antes, 5 603. En una LBLA que los trae impresos se pudo comparar: cerca de uno de cada cincuenta números que se abren todavía es equivocado.
- Las palabras de una Biblia en hebreo abren su entrada del léxico.
- Se corrigieron unos 4 000 números que la RV1960 con números y el interlineal imprimen para otra palabra.
- «De», «desde» y «debajo» ya no abren la entrada aramea en lugar de la hebrea.

**Dentro de los artículos**

- Las palabras hebreas y griegas abren su propia entrada: el 98 % de las hebreas (antes el 51 %) y el 99 % de las griegas (antes el 71 %).
- Las citas detrás de una palabra hebrea ya no se ven partidas.
- Un artículo o un comentario se queda donde estaba al ir a otro versículo y volver.

**Interlineal**

- El texto ya no lleva códigos gramaticales (quedan en 2 Reyes 4:31 y Jeremías 37:4), y las mayúsculas griegas y los acentos españoles están en su sitio.

### Versiones 9 a 11

- **11:** una sola biblioteca para Espada y la beta en el mismo teléfono. Los módulos ocupan su espacio una vez.
- **10:** **Explicar**, las ideas principales de un artículo en palabras sencillas.
- **9:** los artículos largos se muestran enteros, los resaltados tienen copias, y en una Reina-Valera 1960 casi toda palabra abre algo en Léxico (sin respuesta queda el 0,5 %; antes, el 17 %).

## Principios

1. **Hacer esto → pasa aquello** (toque de palabra sincroniza estudio).
2. **Módulos selectivos** — catálogo completo, solo se abren los elegidos.
3. Cuatro recursos: **Biblia · Comentarios · Diccionarios · Léxicos**.
4. Strong sin memorizar códigos: use una Biblia interlineal (p. ej. iRV 1960+).

## Stack

- SwiftUI · iOS / iPadOS 27+
- [GRDB](https://github.com/groue/GRDB.swift) (SQLite solo lectura)
- [ZONOS3-Mini](https://github.com/Zyphra/ZONOS3-Mini) y [ggml](https://github.com/ggml-org/ggml) para leer en voz alta sin conexión
- [LiteRT-LM](https://github.com/google-ai-edge/LiteRT-LM) y Gemma 4 E4B para «Explicar», en el propio dispositivo **(beta)**
- Módulos e-Sword: `.bbli` `.cmti` `.dcti` `.lexi`

## Abrir en Xcode

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
git clone https://github.com/atrejokm301/EspadaSwift.git
cd EspadaSwift
git switch gemma-explicar      # la beta; para la app normal, compartir-biblioteca
./EspadaVoz/fetch-runtime.sh   # una vez: prepara el motor de la voz, demasiado grande para git
xcodegen generate
open EspadaSwift.xcodeproj
```

Firma con su Team (por defecto `RV23UF9649` en `project.yml`).  
Para «Explicar», el iPhone pide además dos permisos de memoria: con ellos firma `build-visuals.sh`.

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

## Explicar (beta)

Junto a las entradas de Comentarios, Diccionarios y Léxicos, **Explicar** dice sus ideas principales en palabras sencillas.
Lo escribe un modelo de IA (Gemma 4 E4B, de Google) que se descarga una vez (3,5 GB) y trabaja sin conexión: el texto no sale del dispositivo.
Cada línea parte de una frase del texto, y al tocarla la frase se ilumina en el original. El original queda siempre a la vista, porque el
modelo se equivoca a veces (unas 3 líneas de cada 100).

## Resaltar

Mantenga pulsado un versículo para darle un color: al versículo entero o solo a las palabras que elija.

Espada guarda una copia por cada día en que cambian los resaltados, las últimas 14. En **Módulos** → **Resaltados** puede guardar o enviar un
archivo con todos, y añadir los de otro dispositivo **(beta)**.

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

### Strong’s desde otras Biblias (beta)

- **Sin números** (NVI, DHH, una inglesa…): si la palabra no está en el mapa, Espada compara esa Biblia entera, una sola vez, con una Reina-Valera con números, y deduce el número. La ficha lo dice: «Número deducido».
- **En hebreo:** la palabra abre el número que el interlineal tiene en ese lugar.

Conviene tener también una Reina-Valera con números (p. ej. RVR 1960+): con ella deduce mejor que con el interlineal.

## Relación con otros proyectos (familia Espada)

| Platform | Where | Stack |
|----------|--------|--------|
| **macOS** | [Espada3.7 `main`](https://github.com/atrejokm301/Espada3.7) | Apple Silicon · Releases |
| **Windows** | [Espada3.7 `windows`](https://github.com/atrejokm301/Espada3.7/tree/windows) | Tauri 2 + WebView2 + e-Sword |
| **iOS / iPadOS** | [EspadaSwift](https://github.com/atrejokm301/EspadaSwift) (este repo) | SwiftUI + GRDB |
| EspadaMobile (legacy) | local | Capacitor + sql.js |

## Datos

Los números Strong mal impresos se corrigieron con el texto hebreo etiquetado de [STEP Bible](https://www.stepbible.org) (Tyndale House, Cambridge), con licencia [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). La app lleva solo números, nada de ese texto.

## Licencia de módulos

Los módulos e-Sword son de usted / sus licencias. Esta app es para **uso personal offline**.  
No se descifran módulos DRM (`.bblx` etc. se marcan 🔒).
